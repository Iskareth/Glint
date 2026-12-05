//  ConversationCodecTests.swift — a conversation's turns as they were sent,
//  and the file a pinned one is kept in (M5 lane C). Synthetic text only.

import Foundation
import Testing
@testable import GlintCore

enum ConversationFixture {
    /// Whole seconds, so a round trip through ISO 8601 is exact.
    static let t0 = Date(timeIntervalSince1970: 1_791_000_000)

    static func turn(asked: String = "Shorter", answer: String = "Thanks, Sam.", outcome: TurnOutcome = .complete,
                     at time: Date = t0, app: String = "Mail",
                     screenshots: [ScreenshotPlaceholder] = []) -> ConversationTurn
    {
        ConversationTurn(kind: .first, time: time, engine: "claude", model: "sonnet", skillNames: ["Work email"],
                         app: app, windowTitle: "Re: Q3 budget", mode: .edit, before: "Hi Sam,",
                         after: "Best, Alex", selection: "Dear Sam, thank you.", asked: asked, answer: answer,
                         outcome: outcome, screenshots: screenshots)
    }

    static func conversation(id: UUID = UUID(), title: String = "Reply to Sam", turns: [ConversationTurn]? = nil,
                             pinned: Bool = false) -> Conversation
    {
        let turns = turns ?? [turn()]
        return Conversation(id: id, title: title, createdAt: t0, updatedAt: turns.last?.time ?? t0,
                            isPinned: pinned, turns: turns)
    }
}

private typealias Fixture = ConversationFixture

@Test func aConversationRoundTripsThroughItsFile() throws {
    let conversation = Fixture.conversation(turns: [
        Fixture.turn(),
        Fixture.turn(asked: "Warmer", answer: "Thanks so much", outcome: .stopped, at: Fixture.t0 + 60),
        Fixture.turn(asked: "Again", answer: "Thank", outcome: .incomplete(.timedOut), at: Fixture.t0 + 120,
                     screenshots: [ScreenshotPlaceholder(pixelWidth: 640, pixelHeight: 400, appName: "FL Studio")]),
    ], pinned: true)
    let data = try ConversationCodec.encode(conversation)
    #expect(try ConversationCodec.decode(data) == conversation)

    let text = try #require(String(data: data, encoding: .utf8))
    #expect(text.contains(#""format":"glint.conversation""#))
    #expect(text.contains(#""version":1"#))
}

@Test func everyErrorKindSurvivesTheFile() throws {
    var names: Set<String> = []
    for kind in TurnOutcome.allKinds {
        let conversation = Fixture.conversation(turns: [Fixture.turn(outcome: .incomplete(kind))])
        let back = try ConversationCodec.decode(ConversationCodec.encode(conversation))
        #expect(back.turns.first?.outcome == .incomplete(kind))
        names.insert(TurnOutcome.name(of: kind))
    }
    #expect(names.count == TurnOutcome.allKinds.count, "every kind has a name of its own")
}

/// Another version's file is recognised as one, so the store lists it as
/// unreadable instead of reading a shape it does not know.
@Test func anotherVersionIsRefusedAsSuch() throws {
    let data = try ConversationCodec.encode(Fixture.conversation())
    let text = try #require(String(data: data, encoding: .utf8))
    let other = Data(text.replacingOccurrences(of: #""version":1"#, with: #""version":2"#).utf8)
    #expect(throws: ConversationCodec.Failure.unsupportedVersion(2)) { try ConversationCodec.decode(other) }
}

@Test func whatIsNotAConversationIsRefused() throws {
    #expect(throws: ConversationCodec.Failure.notAConversation) { try ConversationCodec.decode(Data("[]".utf8)) }
    #expect(throws: ConversationCodec.Failure.notAConversation) {
        try ConversationCodec.decode(Data(#"{"format":"something.else","version":1}"#.utf8))
    }
    #expect(throws: ConversationCodec.Failure.notAConversation) { try ConversationCodec.decode(Data([0xFF, 0x00])) }
    #expect(throws: ConversationCodec.Failure.malformed) {
        try ConversationCodec.decode(Data(#"{"format":"glint.conversation","version":1,"title":"x"}"#.utf8))
    }
}

// MARK: - M9: skills and memories in the file

/// The file a pinned conversation was kept in before M9: each turn's one
/// voice as `voiceName` — or none — and no `skillNames` or `memoryIDs`.
private func fileWrittenBeforeM9(voiceName: String?) throws -> Data {
    let data = try ConversationCodec.encode(Fixture.conversation(turns: [Fixture.turn(), Fixture.turn(asked: "Warmer")]))
    var root = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    let turns = try #require(root["turns"] as? [[String: Any]])
    root["turns"] = turns.map { turn in
        var old = turn
        old["skillNames"] = nil
        old["memoryIDs"] = nil
        if let voiceName { old["voiceName"] = voiceName }
        return old
    }
    return try JSONSerialization.data(withJSONObject: root, options: [.sortedKeys])
}

/// A conversation pinned before M9 still reads — its voice as its one
/// skill, no memories — under the same version, 1: a version bump, or a
/// decoder that required the new keys, would list every pin the owner has
/// as unreadable. Mutation: the synthesized `Codable` (which requires
/// `skillNames`), or reading `voiceName` into nothing.
@Test func aFilePinnedBeforeM9ReadsItsVoiceAsItsSkill() throws {
    let voiced = try ConversationCodec.decode(fileWrittenBeforeM9(voiceName: "Work email"))
    #expect(voiced.turns.map(\.skillNames) == [["Work email"], ["Work email"]])
    #expect(voiced.turns.allSatisfy { $0.memoryIDs.isEmpty })
    #expect(voiced.turns.map(\.asked) == ["Shorter", "Warmer"], "the rest of the turn did not read")

    let plain = try ConversationCodec.decode(fileWrittenBeforeM9(voiceName: nil))
    #expect(plain.turns.allSatisfy { $0.skillNames.isEmpty && $0.memoryIDs.isEmpty })
}

/// What M9 writes: the skills' names and the memories' ids, which read back
/// as written — and never a memory's title or a word of its note, which a
/// pinned file would keep after the note's Forget (THREAT-MODEL T16). A
/// file names `voiceName` no more. Mutations: drop `memoryIDs` from the
/// encoder; keep the memories of a follow-up.
@Test func aPinnedTurnKeepsSkillNamesAndMemoryIDsOnly() throws {
    let memory = MemoryRef(id: "0E3F5C2A-6B1D-4F7A-9C2E-1A2B3C4D5E6F", title: "QX-TITLE-7Q Q3 budget with Ada",
                           text: "QX-NOTE-7Q Ada signs off on the Q3 numbers.")
    let inputs = TurnInputs(mode: .edit, selection: TurnFixture.selection("Dear Sam"), context: TurnFixture.mail,
                            typedPrompt: "Shorter", skills: [TurnFixture.voice()], memories: [memory])
    let first = ConversationTurn.sent(inputs, isFollowUp: false, engine: .claude, model: "sonnet", answer: "Hi",
                                      outcome: .complete, at: Fixture.t0)
    #expect(first.skillNames == ["Work email"])
    #expect(first.memoryIDs == [memory.id])
    let followUp = ConversationTurn.sent(inputs, isFollowUp: true, engine: .claude, model: "sonnet", answer: "Hi!",
                                         outcome: .complete, at: Fixture.t0 + 60)
    #expect(followUp.memoryIDs.isEmpty, "a follow-up sends no memory, so it keeps none")

    let conversation = Fixture.conversation(turns: [first, followUp], pinned: true)
    let data = try ConversationCodec.encode(conversation)
    #expect(try ConversationCodec.decode(data) == conversation)
    let text = try #require(String(data: data, encoding: .utf8))
    #expect(text.contains(memory.id))
    #expect(text.contains(#""skillNames":["Work email"]"#))
    for content in ["QX-TITLE-7Q", "QX-NOTE-7Q", "voiceName"] {
        #expect(!text.contains(content), "\(content) is in the pinned file")
    }
}

/// Several skills on (M9 lane S): a pinned turn stores every skill's name,
/// in the order sent — names only, never a skill's text — and replays none
/// of them: what continues a conversation is the skills on then (DESIGN
/// decision 68). Mutation: store the names sorted.
@Test func aPinnedTurnStoresEverySkillsNameInOrderAndNoText() throws {
    let skills = [TurnFixture.voice(id: "zeta", name: "Zeta", guide: "QX-GUIDE-Z sign off with Cheers."),
                  TurnFixture.voice(id: "alpha", name: "Alpha", guide: "QX-GUIDE-A sign off with Best.")]
    let inputs = TurnInputs(mode: .edit, selection: TurnFixture.selection("Dear Sam"), context: TurnFixture.mail,
                            typedPrompt: "Shorter", skills: skills)
    let turn = ConversationTurn.sent(inputs, isFollowUp: false, engine: .claude, model: "sonnet", answer: "Hi",
                                     outcome: .complete, at: Fixture.t0)
    #expect(turn.skillNames == ["Zeta", "Alpha"])
    let text = try #require(String(data: try ConversationCodec.encode(Fixture.conversation(turns: [turn],
                                                                                          pinned: true)),
                                   encoding: .utf8))
    #expect(text.contains(#""skillNames":["Zeta","Alpha"]"#))
    #expect(!text.contains("QX-GUIDE"), "a skill's text is in the pinned file")
}

// MARK: - A turn as it was sent

/// A turn keeps what was sent: the selection after the envelope's cap — and,
/// from M10a (D1), no text around it, which no turn sends; `before` and
/// `after` stay only to read files pinned before.
@Test func aTurnKeepsTheSelectionAsTheEnvelopeSentIt() {
    let selection = TurnFixture.selection(String(repeating: "s", count: 20_005))
    let context = PromptBuilder.Context(appName: "Mail", windowTitle: "Re: Q3 budget")
    let inputs = TurnInputs(mode: .edit, selection: selection, context: context, typedPrompt: "Shorter",
                            skills: [TurnFixture.voice()])
    let turn = ConversationTurn.sent(inputs, isFollowUp: false, engine: .chatgpt, model: "gpt-5", answer: "Done",
                                     outcome: .complete, at: Fixture.t0)
    #expect(turn.selection.count == PromptBuilder.selectionCharacterCap)
    #expect(turn.before == nil && turn.after == nil)
    #expect(turn.engine == "chatgpt")
    #expect(turn.engineID == .chatgpt)
    #expect(turn.model == "gpt-5")
    #expect(turn.skillNames == ["Work email"])
    #expect(turn.asked == "Shorter")
    #expect(turn.kind == .first)
    #expect(turn.app == "Mail")
    #expect(turn.windowTitle == "Re: Q3 budget")
}

/// A follow-up does not send the selection again, so it keeps none.
@Test func aFollowUpKeepsNoSelection() {
    let inputs = TurnInputs(mode: .edit, selection: TurnFixture.selection("Dear Sam"),
                            context: PromptBuilder.Context(appName: "Mail"),
                            typedPrompt: "Warmer")
    let turn = ConversationTurn.sent(inputs, isFollowUp: true, engine: .claude, model: "", answer: "Hi!",
                                     outcome: .complete, at: Fixture.t0)
    #expect(turn.kind == .followUp)
    #expect(turn.selection == "")
    #expect(turn.before == nil)
    #expect(turn.after == nil)
}

@Test func aChipIsAskedByItsTitleNeverItsTemplate() {
    var inputs = TurnInputs(mode: .edit, selection: TurnFixture.selection("Dear Sam"), context: TurnFixture.mail,
                            instruction: TurnFixture.polish(), typedPrompt: "")
    let alone = ConversationTurn.sent(inputs, isFollowUp: false, engine: .claude, model: "", answer: "x",
                                      outcome: .complete, at: Fixture.t0)
    #expect(alone.asked == "Polish")
    inputs.typedPrompt = "keep it short"
    let typed = ConversationTurn.sent(inputs, isFollowUp: false, engine: .claude, model: "", answer: "x",
                                      outcome: .complete, at: Fixture.t0)
    #expect(typed.asked == "Polish: keep it short")
}

/// A screenshot is kept as its size and app — the placeholder replay says
/// was not kept — and the file never holds a byte of it.
@Test func aScreenshotIsKeptAsAPlaceholderOnly() throws {
    let image = TurnFixture.image(app: "FL Studio", width: 640, height: 400)
    let inputs = TurnInputs(mode: .ask, selection: TurnFixture.selection(""), context: TurnFixture.mail,
                            typedPrompt: "", images: [image])
    let turn = ConversationTurn.sent(inputs, isFollowUp: false, engine: .claude, model: "", answer: "A mixer.",
                                     outcome: .complete, at: Fixture.t0)
    #expect(turn.screenshots == [ScreenshotPlaceholder(pixelWidth: 640, pixelHeight: 400, appName: "FL Studio")])
    #expect(turn.toEarlierTurn().screenshots == turn.screenshots)

    let data = try ConversationCodec.encode(Fixture.conversation(turns: [turn]))
    let text = try #require(String(data: data, encoding: .utf8))
    #expect(!text.contains(image.base64))
    #expect(!text.contains("data:image"))
    #expect(!text.contains("iVBORw0KGgo"))
}

@Test func aTurnReplaysAsWhatWasSent() {
    let turn = Fixture.turn(outcome: .stopped)
    let earlier = turn.toEarlierTurn()
    #expect(earlier.app == "Mail")
    #expect(earlier.mode == .edit)
    #expect(earlier.windowTitle == "Re: Q3 budget")
    #expect(earlier.selection == turn.selection)
    #expect(earlier.asked == "Shorter")
    #expect(earlier.answered == "Thanks, Sam.")
    #expect(earlier.outcome == .stopped)
    #expect(TurnOutcome.incomplete(.processDied).earlier == .incomplete)
    #expect(TurnOutcome.complete.earlier == .complete)
}

@Test func theReplayOfAConversationIsTheBudgetsPlan() throws {
    let conversation = Fixture.conversation(turns: [Fixture.turn(asked: "One"), Fixture.turn(asked: "Two")])
    let plan = try #require(conversation.earlierTurns())
    #expect(plan.turns.map(\.asked) == ["One", "Two"])
    #expect(plan.conversationTitle == "Reply to Sam")
    #expect(Fixture.conversation(turns: []).earlierTurns() == nil)
}

@Test func theDefaultTitleIsTheFirstLineCut() {
    #expect(Conversation.defaultTitle(from: "\n  Make it   warmer \nand shorter") == "Make it warmer")
    let long = String(repeating: "w", count: 80)
    let cut = Conversation.defaultTitle(from: long)
    #expect(cut.count == Conversation.maxTitleCharacters)
    #expect(cut.hasSuffix("…"))
    #expect(Conversation.defaultTitle(from: String(repeating: "w", count: 60)).count == 60)
}
