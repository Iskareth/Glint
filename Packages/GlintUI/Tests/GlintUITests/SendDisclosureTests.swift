//  SendDisclosureTests.swift — what the popover says is sent, as drawn at ⏎,
//  is the request (M10a; THREAT-MODEL A2, T12, T18, T33, §7).
//
//  No tag in the field (the owner's 2026-11-23 call). What a press would send
//  is the model & effort list's first line, the memory icon's notes, a sent
//  screenshot in its exchange's line and a continued conversation's `n
//  earlier left out` — one value, `SendDisclosure`. Each case sets the
//  popover up as App does — the manifest from the turn's inputs
//  (`PromptBuilder.manifest`), the memory control from the notes shown, the
//  screenshot as attached — presses ⏎ through the key router, and at the
//  moment the send leaves reads what the popover draws. That is checked
//  against the request the same inputs make, read back out of its own text
//  (the counts in `<selection>`, the `<context>` app and title, a `<memory>`
//  frame per note with its title, an image per screenshot, the `<earlier>`
//  element) — and against `SendSummary` [Core], which `SendSummaryTests`
//  holds to the same request by What's sent's two oracles
//  (`manifestMatchesEnvelopeAndInputs`). A first turn, a follow-up, a
//  continued conversation, a dropped memory, a removed screenshot, nothing
//  selected, and an error row, where a typed ⏎ sends another turn than `Try
//  again` (the seam review's finding).

import Foundation
@testable import GlintCore
import Testing
@testable import GlintUI

private func selection(_ text: String, title: String? = "Re: Q3 budget") -> Selection {
    Selection(text: text, range: nil, bounds: nil, isEditable: true, pid: 1, bundleID: "com.apple.mail",
              windowTitle: title, boundsSource: .selectionBounds, strategyUsed: .axSelectedText)
}

private func image() throws -> ImageAttachment {
    let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00])
    return try #require(ImageAttachment(data: png, format: .png, pixelWidth: 640, pixelHeight: 400,
                                        origin: ImageOrigin(appName: "FL Studio", windowTitle: "Mixer")))
}

private let route = TurnRoute(engine: .claude, model: "sonnet", acceptsImages: true)
private let noteA = MemoryRef(id: "0E3F5C2A-6B1D-4F7A-9C2E-1A2B3C4D5E6F", title: "Q3 budget with Ada", text: "Ada.")
private let noteB = MemoryRef(id: "9A1B2C3D-0000-4000-8000-000000000002", title: "Release tone", text: "Short.")

/// The values `name="…"` takes in `text`, unescaped enough for these
/// fixtures (no quotes in them).
private func attributes(_ name: String, of head: String, in text: String) -> [String] {
    text.components(separatedBy: head).dropFirst().compactMap { piece in
        // The element's attributes, up to its `>`: the head ate the space
        // before the first.
        let rest = " " + (piece.split(separator: ">", maxSplits: 1).first.map(String.init) ?? "")
        guard let start = rest.range(of: " \(name)=\"") else { return nil }
        let value = rest[start.upperBound...]
        guard let end = value.firstIndex(of: "\"") else { return nil }
        return String(value[..<end])
    }
}

private func selectionSent(in user: String) -> String? {
    guard let open = user.range(of: "<selection>\n"),
          let close = user.range(of: "\n</selection>", range: open.upperBound ..< user.endIndex) else { return nil }
    return String(user[open.upperBound ..< close.lowerBound])
}

/// What the popover draws at ⏎, checked against the request's own text.
private func expectDisclosure(_ drawn: SendDisclosure, describes user: String, imageCount: Int,
                              sourceLocation: SourceLocation = #_sourceLocation)
{
    // The first line: the count and the app when a selection goes, the app
    // alone when none does, the window's title whenever `<context>` has one,
    // and a follow-up's own line when no `<context>` goes at all.
    let app = attributes("app", of: "<context ", in: user).first
    let title = attributes("title", of: "<context ", in: user).first
    if let app {
        if let sent = selectionSent(in: user) {
            let count = SelectionSummary.counting(text: sent, appName: "", windowTitle: nil, wasTruncated: false)
            #expect(drawn.firstLine.hasPrefix(count.countPhrase + " from " + app),
                    "\(drawn.firstLine) for \(count.countPhrase) from \(app)", sourceLocation: sourceLocation)
        } else {
            #expect(drawn.firstLine.hasPrefix("From " + app), "\(drawn.firstLine): the app goes",
                    sourceLocation: sourceLocation)
        }
        if let title {
            #expect(drawn.firstLine.contains(" — '\(title)'"), "\(drawn.firstLine): the title goes",
                    sourceLocation: sourceLocation)
            #expect(drawn.firstLineLabel.contains("'\(title)'"), sourceLocation: sourceLocation)
        } else {
            #expect(!drawn.firstLine.contains(" — '"), "\(drawn.firstLine): no title goes",
                    sourceLocation: sourceLocation)
        }
    } else {
        #expect(selectionSent(in: user) == nil, sourceLocation: sourceLocation)
        #expect(drawn.firstLine == Copy.ModelEffort.followUpFirstLine(screenshots: imageCount),
                "\(drawn.firstLine): a follow-up's line", sourceLocation: sourceLocation)
    }

    // The memory icon: there only while a note goes, each named, in the
    // order sent.
    let memoryTitles = attributes("title", of: "<memory ", in: user)
    #expect(drawn.showsMemoryIcon == !memoryTitles.isEmpty, sourceLocation: sourceLocation)
    #expect(drawn.memoryNotes.map(\.title) == memoryTitles, "each note named, as sent",
            sourceLocation: sourceLocation)

    #expect(drawn.screenshots.count == imageCount, sourceLocation: sourceLocation)

    let omitted = attributes("omitted", of: "<earlier ", in: user).first.flatMap(Int.init) ?? 0
    #expect((drawn.earlierLeftOut?.contains("\(omitted) earlier left out") ?? false) == (omitted > 0),
            "\(String(describing: drawn.earlierLeftOut)) for \(omitted) left out", sourceLocation: sourceLocation)
}

/// The popover in `state`, set up as App sets it for `manifest` (and, on an
/// error row, `fieldManifest` — what a typed ⏎ sends), with ⏎ recording what
/// it draws at the moment the field's turn leaves.
@MainActor
private func returnDraws(state: PopoverState, manifest: SendManifest, fieldManifest: SendManifest? = nil,
                         notes: [MemoryRef] = [], attachment: AttachmentSummary? = nil) -> SendDisclosure?
{
    let model: SessionModel = switch state {
    case .prompt: PopoverFixtures.model(for: .prompt)
    case .error: PopoverFixtures.model(for: .errorEmpty)
    default: PopoverFixtures.model(for: .result)
    }
    model.announcementSink = { _, _ in }
    model.manifest = manifest
    model.fieldManifest = fieldManifest
    model.memoryControl = notes.isEmpty ? nil
        : MemoryControlState(notes: notes.map { .init(id: $0.id, title: $0.title) })
    model.attachment = attachment
    model.promptText = "make it warmer"
    var drawn: SendDisclosure?
    model.callbacks.send = { _ in drawn = model.sendDisclosure }
    model.callbacks.sendFollowUp = { _ in drawn = model.sendDisclosure }
    let router = PopoverKeyRouter(model: model)
    model.focus = .field
    router.handleFromField(KeyChord(.enterOrReturn))
    return drawn
}

@Suite("What the popover says is sent, as drawn at ⏎")
struct SendDisclosureTests {
    /// A first turn with a memory, a screenshot and a continued conversation.
    /// Mutations: name the memories the control shows rather than the
    /// manifest's; name them in the control's order; draw no `earlier left
    /// out`; the first line without the window title.
    @MainActor
    @Test func aFirstTurnsDisclosureIsItsRequest() throws {
        let shot = try image()
        let earlier = try #require(ReplayBudget.plan([
            EarlierTurn(app: "Mail", mode: .edit, windowTitle: nil, selection: "x", asked: "a", answered: "b",
                        outcome: .complete),
            EarlierTurn(app: "Mail", mode: .edit, windowTitle: nil, selection: "y", asked: "c", answered: "d",
                        outcome: .complete),
        ], title: "Q3 budget", maxCharacters: 3))
        let inputs = TurnInputs(mode: .edit, selection: selection("See you on Friday, Sam."),
                                context: .init(appName: "Mail", windowTitle: "Re: Q3 budget"),
                                typedPrompt: "make it warmer", images: [shot], earlier: earlier,
                                memories: [noteA, noteB])
        let drawn = try #require(returnDraws(state: .prompt, manifest: PromptBuilder.manifest(inputs, route: route),
                                             notes: [noteB, noteA],
                                             attachment: AttachmentSummary(image: shot, isSent: false)))
        let request = PromptBuilder.request(inputs, route: route)
        expectDisclosure(drawn, describes: request.user, imageCount: request.images.count)
        #expect(drawn == SendDisclosure.of(SendSummary.of(PromptBuilder.manifest(inputs, route: route)),
                                           memoryNotes: [.init(id: noteA.id, title: noteA.title),
                                                         .init(id: noteB.id, title: noteB.title)]))
        #expect(drawn.firstLine == "5 words from Mail — 'Re: Q3 budget'")
        #expect(drawn.memoryNotes.map(\.id) == [noteA.id, noteB.id], "in the order sent")
    }

    /// A dropped memory is in no list and no frame; a removed screenshot in
    /// no list and no image. What is drawn at ⏎ is the turn that goes.
    /// Mutation: the notes drawn from the control shown before the drop.
    @MainActor
    @Test func aDroppedMemoryAndARemovedScreenshotAreNeitherShownNorSent() throws {
        let inputs = TurnInputs(mode: .edit, selection: selection("See you then."),
                                context: .init(appName: "Mail", windowTitle: nil), typedPrompt: "make it warmer",
                                memories: [noteA])
        let drawn = try #require(returnDraws(state: .prompt, manifest: PromptBuilder.manifest(inputs, route: route),
                                             notes: [noteA]))
        let request = PromptBuilder.request(inputs, route: route)
        #expect(!request.user.contains(noteB.title))
        expectDisclosure(drawn, describes: request.user, imageCount: 0)
        #expect(drawn.memoryNotes.map(\.title) == [noteA.title])
        #expect(drawn.screenshots.isEmpty)
    }

    /// **Nothing selected still says the app and the window** — Ask, Compose
    /// at a caret: `<context>` names them with every first turn, so the first
    /// line does (the seam review's finding; THREAT-MODEL A2). Mutation: no
    /// first line with nothing selected.
    @MainActor
    @Test func nothingSelectedSaysTheAppAndTheWindow() throws {
        for (title, line) in [("Downloads", "From Finder — 'Downloads'"), (nil, "From Finder")] as [(String?, String)] {
            let inputs = TurnInputs(mode: .ask, selection: selection("", title: title),
                                    context: .init(appName: "Finder", windowTitle: title), typedPrompt: "x")
            let drawn = try #require(returnDraws(state: .prompt,
                                                 manifest: PromptBuilder.manifest(inputs, route: route)))
            expectDisclosure(drawn, describes: PromptBuilder.request(inputs, route: route).user, imageCount: 0)
            #expect(drawn.firstLine == line)
            #expect(!drawn.showsMemoryIcon)
        }
    }

    /// Below an answer the field sends a follow-up: only the reply and any
    /// screenshot go, so the first line says that and nothing of a source.
    /// Mutation: draw a follow-up as a first turn.
    @MainActor
    @Test func aFollowUpSaysOnlyTheReplyGoes() throws {
        let shot = try image()
        for images in [[shot], []] {
            let manifest = PromptBuilder.manifest(followUp: "make it warmer", images: images, route: route,
                                                  mode: .edit, appName: "Mail")
            let drawn = try #require(returnDraws(state: .result, manifest: manifest,
                                                 attachment: images.isEmpty ? nil
                                                     : AttachmentSummary(image: shot, isSent: false)))
            let followUp = PromptBuilder.followUp(prompt: "make it warmer", images: images)
            expectDisclosure(drawn, describes: followUp.user, imageCount: followUp.images.count)
            #expect(!drawn.showsMemoryIcon && drawn.earlierLeftOut == nil)
        }
    }

    /// **An error row draws what a typed ⏎ sends, not what `Try again` does**
    /// (the seam review's finding). After a failed follow-up with no answer
    /// retained, `Try again` would continue the conversation — a follow-up —
    /// while a typed ⏎ sends a first turn over the selection; after a failed
    /// first turn with a memory, `Try again` sends the note again while a
    /// typed first turn from an error row carries none
    /// (`MemoryRules.firstTurnMemories`). Each is checked against the request
    /// the typed turn builds. Mutation: `sendSummary` reading `manifest` on an
    /// error row.
    @MainActor
    @Test func anErrorRowDrawsWhatATypedReturnSends() throws {
        let typed = TurnInputs(mode: .edit, selection: selection("See you on Friday, Sam."),
                               context: .init(appName: "Mail", windowTitle: "Re: Q3 budget"),
                               typedPrompt: "make it warmer")
        // A held conversation: `Try again` is a follow-up.
        let retryFollowUp = PromptBuilder.manifest(followUp: "shorter", images: [], route: route, mode: .edit,
                                                   appName: "Mail")
        // An ended one, or a failed first turn: `Try again` sends its memory.
        var failedFirst = typed
        failedFirst.memories = [noteA]
        let retryFirst = PromptBuilder.manifest(failedFirst, route: route)
        for retry in [retryFollowUp, retryFirst] {
            let drawn = try #require(returnDraws(state: .error, manifest: retry,
                                                 fieldManifest: PromptBuilder.manifest(typed, route: route),
                                                 notes: [noteA]))
            expectDisclosure(drawn, describes: PromptBuilder.request(typed, route: route).user, imageCount: 0)
            #expect(drawn.firstLine == "5 words from Mail — 'Re: Q3 budget'")
            #expect(!drawn.showsMemoryIcon, "no memory goes with a typed turn from an error row")
        }
        // The typed turn is a first turn there: no answer is retained, so ⏎
        // is `send`, and App's disclosure asks the same rule the send does
        // (`isFollowUpField`, `SessionRules.typedTurnIsFollowUp`).
        let model = PopoverFixtures.model(for: .errorEmpty)
        model.promptText = "make it warmer"
        #expect(!model.hasResultArea && !model.isFollowUpField)
        #expect(KeyMap.action(for: KeyChord(.enterOrReturn), in: model.keyContext) == .send)
        #expect(MemoryRules.firstTurnMemories([], state: .error).isEmpty)
        // What's sent (⌘I) still lists the turn `Try again` sends.
        model.manifest = retryFirst
        model.fieldManifest = PromptBuilder.manifest(typed, route: route)
        #expect(model.manifest?.memoryIDs == [noteA.id])
        #expect(model.sendSummary?.memoryIDs == [])
    }

    /// App's error-row disclosure and the send it describes ask one rule: a
    /// typed turn is a follow-up exactly when the key is `sendFollowUp` and an
    /// engine holds the conversation — with an answer retained or not, held
    /// or not. Mutation: `isFollowUpField` true on an error row with no
    /// answer.
    @MainActor
    @Test func theErrorRowsDisclosureAndItsSendAgree() {
        for scenario in [PopoverFixtures.Scenario.errorEmpty, .errorWithResult] {
            let model = PopoverFixtures.model(for: scenario)
            model.promptText = "make it warmer"
            let key = KeyMap.action(for: KeyChord(.enterOrReturn), in: model.keyContext)
            for held in [EngineID.claude, nil] {
                let disclosed = SessionRules.typedTurnIsFollowUp(conversation: held,
                                                                 continuesConversation: model.isFollowUpField)
                let sent = SessionRules.continuesConversation(followUp: key == .sendFollowUp,
                                                              conversationHeld: held != nil)
                #expect(disclosed == sent, "\(scenario), held: \(String(describing: held))")
            }
        }
    }

    /// **A dropped note is never sent** (T33's guard; the plan's §2):
    /// through the keys, as the user does it — ⏎ on the memory icon opens the
    /// notes, ⌫ on a row drops that note with words in the field, and the
    /// turn ⏎ then sends carries the other note alone, as the popover says.
    /// Mutations: ⌫ on a memory row left to a typed field (`KeyMap`);
    /// `MemoryRules.dropping` keeping the row; the first turn built from the
    /// notes before the drop.
    @MainActor
    @Test func aNoteDroppedFromTheMemoryIconsListIsNeverSent() throws {
        let model = PopoverFixtures.model(for: .prompt)
        model.announcementSink = { _, _ in }
        let first = StoredMemory(id: UUID(), fileName: "2026-11-23 Ada.md", created: nil, body: "QX-KEPT",
                                 links: .none)
        let second = StoredMemory(id: UUID(), fileName: "2026-11-23 Budget.md", created: nil, body: "QX-DROPPED",
                                  links: .none)
        var picks = [first, second].map { MemoryPick(memory: $0, text: $0.body, shortened: false, linkedFrom: nil) }
        let selected = selection("See you on Friday, Sam.")
        func inputs() -> TurnInputs {
            TurnInputs(mode: .edit, selection: selected, context: .init(appName: "Mail", windowTitle: "Re: Q3 budget"),
                       typedPrompt: model.promptText,
                       memories: MemoryRules.firstTurnMemories(picks, state: model.state))
        }
        // As `MemoryWiring` [App] shows them.
        func show() {
            model.memoryControl = MemoryRules.control(for: picks)
            if model.list?.kind == .memories { model.list = MemoryRules.list(picks) }
            model.manifest = PromptBuilder.manifest(inputs(), route: route)
        }
        show()
        model.callbacks.openMemories = { model.openMemoriesList(MemoryRules.list(picks)) }
        model.callbacks.deleteListRow = { kind, rowID in
            guard kind == .memories else { return }
            picks = MemoryRules.dropping(rowID, from: picks)
            show()
        }
        var sent: (request: Request, drawn: SendDisclosure?)?
        model.callbacks.send = { _ in sent = (PromptBuilder.request(inputs(), route: route), model.sendDisclosure) }
        let router = PopoverKeyRouter(model: model)

        #expect(model.showsMemoryIcon)
        model.promptText = "make it warmer"
        model.focus = .memoryIcon
        router.handle(KeyChord(.enterOrReturn))
        #expect(model.list?.kind == .memories)
        // The second note's row, with words in the field.
        router.handle(KeyChord(.downArrow))
        #expect(model.focus == .listRow(1))
        router.handle(KeyChord(.delete))
        #expect(picks.map(\.id) == [first.id])
        model.focus = .field
        router.handleFromField(KeyChord(.enterOrReturn))
        let turn = try #require(sent)
        #expect(turn.request.user.contains("QX-KEPT"))
        #expect(!turn.request.user.contains("QX-DROPPED"), "a dropped note went")
        let drawn = try #require(turn.drawn)
        expectDisclosure(drawn, describes: turn.request.user, imageCount: 0)
        #expect(drawn.memoryNotes.map(\.id) == [first.id.uuidString])
    }

    /// The first line's words: `142 words from Mail — 'Re: Q3 budget'`, `·
    /// truncated` past the cap, characters where words say nothing, the app
    /// alone with nothing selected; VoiceOver hears the title as a window's.
    @Test func theFirstLinesWords() {
        func line(_ source: SendSummary.Source) -> String {
            SendDisclosure.of(SendSummary(source: source, memoryIDs: [], screenshots: [], continues: nil,
                                          isFollowUp: false)).firstLine
        }
        #expect(line(.init(words: 142, characters: 812, truncated: false, appName: "Mail",
                           windowTitle: "Re: Q3 budget")) == "142 words from Mail — 'Re: Q3 budget'")
        #expect(line(.init(words: 3_100, characters: 20_000, truncated: true, appName: "Mail", windowTitle: nil))
            == "3,100 words from Mail · truncated")
        #expect(line(.init(words: 1, characters: 4, truncated: false, appName: "Notes", windowTitle: nil))
            == "1 word from Notes")
        #expect(line(.init(words: 0, characters: 0, truncated: false, appName: "Finder", windowTitle: "Downloads"))
            == "From Finder — 'Downloads'")
        let source = SendSummary.Source(words: 142, characters: 812, truncated: false, appName: "Mail",
                                        windowTitle: "Re: Q3 budget")
        #expect(Copy.ModelEffort.firstLineLabel(source)
            == "Sending 142 words from Mail, and the window's title, 'Re: Q3 budget'")
        #expect(Copy.ModelEffort.followUpFirstLine(screenshots: 0) == "Only your reply goes")
        #expect(Copy.ModelEffort.followUpFirstLine(screenshots: 2) == "Your reply and 2 screenshots")
        #expect(Copy.PastConversations.earlierLeftOut(.init(title: "Q3", included: 3, omitted: 2, shortened: false))
            == "2 earlier left out")
        #expect(Copy.PastConversations.earlierLeftOut(.init(title: "Q3", included: 3, omitted: 0, shortened: true))
            == "Last turn shortened")
        #expect(Copy.PastConversations.earlierLeftOut(.init(title: "Q3", included: 3, omitted: 0, shortened: false))
            == nil)
    }

    /// What a turn sent stays on its exchange: the screenshots drawn small in
    /// its line, and the replay atop the conversation — what went, never
    /// what is pending since. Mutation: the exchange's screenshots read from
    /// the attachment rather than the turn.
    @MainActor
    @Test func anExchangeKeepsWhatItsTurnSent() throws {
        let shot = try image()
        let earlier = try #require(ReplayBudget.plan([
            EarlierTurn(app: "Mail", mode: .edit, windowTitle: nil, selection: "x", asked: "a", answered: "b",
                        outcome: .complete),
            EarlierTurn(app: "Mail", mode: .edit, windowTitle: nil, selection: "y", asked: "c", answered: "d",
                        outcome: .complete),
        ], title: "Q3 budget", maxCharacters: 3))
        let inputs = TurnInputs(mode: .edit, selection: selection("See you then."), context: .init(appName: "Mail"),
                                typedPrompt: "make it warmer", images: [shot], earlier: earlier)
        let model = PopoverFixtures.model(for: .prompt)
        model.manifest = PromptBuilder.manifest(inputs, route: route)
        let before = try #require(model.earlierLeftOutLine)
        model.beginStreaming(sentPrompt: "make it warmer",
                             sends: SendSummary.of(PromptBuilder.manifest(inputs, route: route)))
        let request = PromptBuilder.request(inputs, route: route)
        let latest = try #require(model.exchanges.last)
        #expect(latest.screenshots.count == request.images.count)
        #expect(latest.screenshots.first?.appName == "FL Studio")
        let omitted = attributes("omitted", of: "<earlier ", in: request.user).first.flatMap(Int.init) ?? 0
        #expect(omitted == 1 && model.earlierLeftOutLine == "1 earlier left out" && before == "1 earlier left out")
        // A follow-up's exchange sends no replay and keeps the line atop.
        model.finishTurn()
        model.beginStreaming(sentPrompt: "shorter", sends: SendSummary.of(PromptBuilder.manifest(
            followUp: "shorter", images: [], route: route, mode: .edit, appName: "Mail")))
        #expect(model.exchanges.last?.screenshots.isEmpty == true && model.exchanges.last?.earlier == nil)
        #expect(model.earlierLeftOutLine == "1 earlier left out")
    }

    /// Nothing is said where the field does not send: while a turn streams,
    /// in the Act state, or in the card and notice layouts.
    @MainActor
    @Test func theDisclosureIsDrawnOnlyWhereTheFieldSends() {
        let model = PopoverFixtures.model(for: .prompt)
        model.manifest = PromptBuilder.manifest(
            TurnInputs(mode: .edit, selection: selection("See you then."), context: .init(appName: "Mail"),
                       typedPrompt: "x", memories: [noteA]), route: route)
        model.memoryControl = MemoryControlState(notes: [.init(id: noteA.id, title: noteA.title)])
        #expect(model.sendDisclosure != nil && model.showsMemoryIcon)
        model.beginStreaming(sentPrompt: "x")
        #expect(model.sendDisclosure == nil && !model.showsMemoryIcon)
        #expect(!model.focusOrder.contains(.memoryIcon))
    }
}

// MARK: - App feeds it (CLAUDE.md's pattern 2: a tested value no caller feeds)

/// The repository root, from this file's own path.
private let repository = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()

/// The body of `func name(` in `source`, to the next `func ` at its indent.
private func body(of name: String, in source: String) -> String? {
    guard let start = source.range(of: "func \(name)(") else { return nil }
    let rest = source[start.upperBound...]
    let end = rest.range(of: "\n    func ")?.lowerBound ?? rest.endIndex
    return codeLines(of: String(rest[..<end])).joined(separator: "\n")
}

/// App sets the error row's typed turn with its retry, keeps the retry when
/// a capture or a memory refreshes the row, and gives each exchange the
/// summary of the turn it sends. Mutations: `discloseRetry` without the
/// field's manifest; `refreshDisclosure` writing the typed turn over the
/// retry; `beginStreaming` without `sends:`.
@Test func appFeedsTheErrorRowsTypedTurnAndEachExchange() throws {
    let request = try String(contentsOf: repository.appendingPathComponent("App/Coordinator+Request.swift"),
                             encoding: .utf8)
    let retry = try #require(body(of: "discloseRetry", in: request))
    #expect(retry.contains("session.fieldManifest = nextTurnManifest()"))
    let refresh = try #require(body(of: "refreshDisclosure", in: request))
    #expect(refresh.contains("if session.state == .error {")
        && refresh.contains("session.fieldManifest = nextTurnManifest(route: route)")
        && refresh.contains("} else if let next = nextTurnManifest(route: route) {"))
    let turns = try String(contentsOf: repository.appendingPathComponent("App/Coordinator+Turns.swift"),
                           encoding: .utf8)
    #expect(codeLines(of: turns).joined(separator: "\n").contains("sends: SendSummary.of(SessionRules.manifest("))
}
