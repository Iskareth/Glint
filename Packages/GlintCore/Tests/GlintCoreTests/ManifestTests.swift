//  ManifestTests.swift — "What's sent" says what is sent (THREAT-MODEL T12,
//  DESIGN decision L18).
//
//  The manifest is checked against two oracles that know nothing of how it
//  is made: the counts read back out of the request's own text, and the
//  inputs the turn was built from. A manifest that drifted from the envelope
//  fails the first; one that drifted from the inputs fails the second.

import Foundation
import Testing
@testable import GlintCore

private typealias F = TurnFixture

/// The bodies of every `<name>` frame in `message`, in order.
func frames(_ name: String, in message: String) -> [String] {
    var bodies: [String] = []
    var rest = message[...]
    while let opened = rest.range(of: "<\(name)>\n"),
          let closed = rest.range(of: "\n</\(name)>", range: opened.upperBound ..< rest.endIndex)
    {
        bodies.append(String(rest[opened.upperBound ..< closed.lowerBound]))
        rest = rest[closed.upperBound...]
    }
    return bodies
}

/// A body as the data was, without the zero-width spaces that disarm planted
/// tags.
func unarmed(_ body: String) -> String {
    body.replacingOccurrences(of: "\u{200B}", with: "")
}

/// Every element of `message` that opens with `head` (`"<image "`), up to
/// its `>`: attribute values are escaped, so the first `>` ends it.
func elements(_ head: String, in message: String) -> [Substring] {
    var found: [Substring] = []
    var rest = message[...]
    while let start = rest.range(of: head), let end = rest[start.upperBound...].firstIndex(of: ">") {
        found.append(rest[start.lowerBound ..< end])
        rest = rest[end...]
    }
    return found
}

/// The value of `name` on `element`, unescaped; `nil` when it has none.
func attribute(_ name: String, of element: Substring) throws -> String? {
    guard let range = element.range(of: " \(name)=\"") else { return nil }
    let rest = element[range.upperBound...]
    let close = try #require(rest.firstIndex(of: "\""))
    return rest[..<close]
        .replacingOccurrences(of: "&quot;", with: "\"")
        .replacingOccurrences(of: "&lt;", with: "<")
        .replacingOccurrences(of: "&gt;", with: ">")
        .replacingOccurrences(of: "&amp;", with: "&")
}

func number(_ name: String, of element: Substring) throws -> Int {
    let text = try #require(try attribute(name, of: element))
    return try #require(Int(text))
}

/// Oracle 2: every field the manifest has, read back out of the request it
/// describes and nothing else. Only the engine is not in the text — by design
/// (`requestsDifferOnlyInModelAcrossEngines`) — and oracle 1 checks it.
///
/// Assumes the typed prompt, when there is one, does not end with `>`.
private func expectManifest(_ manifest: SendManifest, describes request: Request) throws {
    let user = request.user
    #expect(manifest.model == request.model)

    let context = try #require(elements("<context ", in: user).first)
    #expect(manifest.appName == (try attribute("app", of: context)))
    #expect(manifest.mode.rawValue == (try attribute("mode", of: context)))
    #expect(manifest.windowTitle == (try attribute("title", of: context)))
    // No document text beyond the selection (M10a, D1): the context element
    // is attributes only, and no `<before>` or `<after>` frame is written.
    #expect(user.contains("></context>\n"))
    #expect(frames("before", in: user).isEmpty && frames("after", in: user).isEmpty)

    let selection = frames("selection", in: user).first.map(unarmed) ?? ""
    #expect(manifest.selectionCharacters == selection.count)
    #expect(manifest.selectionWords == SendManifest.words(in: selection))

    // The typed prompt is the last part; without one the message ends at its
    // last frame. An instruction is the first part of the body, before any
    // frame.
    #expect(manifest.hasTypedPrompt == !user.hasSuffix(">"))
    let body = try #require(user.range(of: "\n\n")).upperBound
    let opensWithAFrame = ["<earlier ", "<memory ", "<context "].contains { user[body...].hasPrefix($0) }
    #expect((manifest.actionTitle != nil) == !opensWithAFrame)

    // Every memory the user message frames, one `<memory>` each and in
    // order — named by the manifest by its id, which the frame never
    // carries — and none in the system prompt (M9 lane M).
    #expect(manifest.memoryIDs.count == elements("<memory ", in: user).count)
    #expect(elements("<memory ", in: request.system).isEmpty)
    #expect(frames("memory", in: user).isEmpty || user.contains(PromptBuilder.memoryLine))

    // Every skill the system prompt frames, by name and in order.
    let skills = try elements("<skill ", in: request.system).map { try #require(try attribute("name", of: $0)) }
    #expect(manifest.skillNames == skills)

    let images = try elements("<image ", in: user).map {
        SendManifest.ImageSummary(pixelWidth: try number("width", of: $0), pixelHeight: try number("height", of: $0),
                                  appName: try #require(try attribute("app", of: $0)),
                                  windowTitle: try attribute("title", of: $0))
    }
    #expect(manifest.images == images)

    let earlier = try elements("<earlier ", in: user).first.map { element in
        let shortened = try attribute("shortened", of: element).map { try #require(EarlierTurns.Shortening(rawValue: $0)) }
        let characters = ["selected", "asked", "answered"]
            .flatMap { frames($0, in: user) }
            .reduce(0) { $0 + unarmed($1).count }
        return SendManifest.EarlierSummary(title: try #require(try attribute("conversation", of: element)),
                                           included: try number("turns", of: element),
                                           omitted: try number("omitted", of: element),
                                           characters: characters, shortened: shortened)
    }
    #expect(manifest.earlier == earlier)
    #expect(manifest.earlier?.included ?? 0 == elements("<turn ", in: user).count)
}

@Test func manifestMatchesEnvelopeAndInputs() throws {
    // Over the caps everywhere a cap applies, so a manifest counting what it
    // was given rather than what is sent cannot pass.
    let selected = String(repeating: "one ", count: 5_100)
    let sentSelection = String(selected.prefix(PromptBuilder.selectionCharacterCap))
    let image = F.image(app: "FL Studio", title: "Mixer", width: 1_280, height: 800)
    let earlier = F.continuation
    let voice = F.voice()
    let instruction = F.polish()
    let inputs = TurnInputs(mode: .edit, selection: F.selection(selected),
                            context: .init(appName: "Mail", windowTitle: "Re: Q3 budget"),
                            instruction: instruction, typedPrompt: "and warmer", images: [image], earlier: earlier,
                            skills: [voice], memories: [F.memory()], appHints: "The text is part of an email.")
    let route = TurnRoute(engine: .chatgpt, model: "gpt-5.5", acceptsImages: true)
    let manifest = PromptBuilder.manifest(inputs, route: route)
    let request = PromptBuilder.request(inputs, route: route)

    // Oracle 1: the inputs.
    #expect(manifest.engine == .chatgpt)
    #expect(manifest.model == "gpt-5.5")
    #expect(manifest.mode == .edit)
    #expect(manifest.appName == "Mail")
    #expect(manifest.windowTitle == "Re: Q3 budget")
    #expect(manifest.selectionCharacters == PromptBuilder.selectionCharacterCap)
    #expect(manifest.selectionWords == 5_000, "the words of what is sent, not of what was selected")
    #expect(manifest.selectionWasTruncated == true)
    #expect(manifest.skillNames == [voice.name])
    #expect(manifest.memoryIDs == [F.memory().id])
    #expect(manifest.actionTitle == instruction.title)
    #expect(manifest.hasTypedPrompt)
    #expect(manifest.images == [SendManifest.ImageSummary(pixelWidth: 1_280, pixelHeight: 800, appName: "FL Studio",
                                                          windowTitle: "Mixer")])
    #expect(manifest.earlier == SendManifest.EarlierSummary(title: earlier.conversationTitle,
                                                            included: earlier.turns.count, omitted: earlier.omitted,
                                                            characters: earlier.characters,
                                                            shortened: earlier.shortened))
    #expect(sentSelection.hasSuffix("one "))

    // Oracle 2: the envelope itself.
    try expectManifest(manifest, describes: request)
}

/// The fields a rich turn leaves set, unset: a chip on an empty prompt, an
/// empty window title, a voice with no guide (which sends
/// nothing) and a continuation whose newest turn was cut.
@Test func aSparseManifestNamesNothingThatIsNotSent() throws {
    let newest = F.turn(asked: "Shorter", answered: String(repeating: "a", count: 60))
    let earlier = try #require(ReplayBudget.plan([F.turn(asked: "x", answered: "y"), newest], title: "Notes",
                                                 maxCharacters: 40))
    #expect(earlier.shortened == .answer)
    let inputs = TurnInputs(mode: .edit, selection: F.selection("See you then.", title: ""),
                            context: .init(appName: "Notes", windowTitle: ""), instruction: F.polish(),
                            earlier: earlier, skills: [F.voice(guide: "")])
    let manifest = PromptBuilder.manifest(inputs, route: F.claude)
    let request = PromptBuilder.request(inputs, route: F.claude)

    // Oracle 1: the inputs.
    #expect(manifest.windowTitle == nil)
    #expect(manifest.skillNames.isEmpty)
    #expect(manifest.memoryIDs.isEmpty)
    #expect(manifest.actionTitle == "Polish")
    #expect(manifest.hasTypedPrompt == false)
    #expect(manifest.images.isEmpty)
    #expect(manifest.earlier == SendManifest.EarlierSummary(title: "Notes", included: 1, omitted: 1, characters: 40,
                                                            shortened: .answer))

    // Oracle 2: the envelope.
    try expectManifest(manifest, describes: request)
}

/// M9's seam: a first turn's manifest names its skills by name, in the
/// order the system prompt frames them, and its memories by `glint-id`
/// only — never a memory's title or a word of its note, which What's sent
/// and the Inspector would show and keep. A skill with no body sends
/// nothing and is not named; a follow-up names neither. Mutations: name a
/// memory by its title; drop `memoryIDs`; name every skill, bodies or not.
@Test func aManifestNamesSkillsByNameAndMemoriesByIDOnly() throws {
    let first = F.memory(title: "QX-TITLE-1", text: "QX-NOTE-1")
    let second = F.memory(id: "9A1B2C3D-0000-4000-8000-000000000002", title: "QX-TITLE-2", text: "QX-NOTE-2")
    let inputs = TurnInputs(mode: .edit, selection: F.selection("See you then."), context: F.mail,
                            typedPrompt: "Shorter",
                            skills: [F.voice(name: "Work email"), F.voice(name: "Empty", guide: ""),
                                     F.voice(name: "Sign-off", guide: "Sign off with 'Best'.")],
                            memories: [first, second])
    let manifest = PromptBuilder.manifest(inputs, route: F.claude)
    #expect(manifest.skillNames == ["Work email", "Sign-off"])
    #expect(manifest.memoryIDs == [first.id, second.id])
    let described = String(describing: manifest)
    for content in ["QX-TITLE", "QX-NOTE"] {
        #expect(!described.contains(content), "the manifest holds \(content)")
    }
    try expectManifest(manifest, describes: PromptBuilder.request(inputs, route: F.claude))

    let continued = PromptBuilder.manifest(followUp: "warmer", images: [], route: F.claude, mode: .edit,
                                           appName: "Mail")
    #expect(continued.skillNames.isEmpty && continued.memoryIDs.isEmpty)
}

@Test func aBareAskManifestNamesNothingThatIsNotSent() throws {
    let inputs = TurnInputs(mode: .ask, selection: F.selection("", title: nil), context: .init(appName: "Finder"),
                            typedPrompt: "What day is it in Tokyo?")
    let manifest = PromptBuilder.manifest(inputs, route: F.claude)
    #expect(manifest.selectionCharacters == 0)
    #expect(manifest.selectionWords == 0)
    #expect(manifest.windowTitle == nil)
    #expect(manifest.skillNames.isEmpty)
    #expect(manifest.memoryIDs.isEmpty)
    #expect(manifest.actionTitle == nil)
    #expect(manifest.images.isEmpty)
    #expect(manifest.earlier == nil)
    #expect(manifest.model == "sonnet")
    try expectManifest(manifest, describes: PromptBuilder.request(inputs, route: F.claude))
}

/// The reader's cut and the envelope's own both count as truncated.
@Test func truncationComesFromTheReaderOrTheEnvelope() {
    let atCap = String(repeating: "s", count: PromptBuilder.selectionCharacterCap)
    func manifest(_ text: String, readerCut: Bool) -> SendManifest {
        PromptBuilder.manifest(TurnInputs(mode: .read, selection: F.selection(text, wasTruncated: readerCut),
                                          context: F.mail, typedPrompt: "Summarize"), route: F.claude)
    }
    #expect(manifest(atCap, readerCut: false).selectionWasTruncated == false)
    #expect(manifest(atCap, readerCut: true).selectionWasTruncated == true)
    #expect(manifest(atCap + "s", readerCut: false).selectionWasTruncated == true)
    #expect(manifest(atCap + "s", readerCut: false).selectionCharacters == PromptBuilder.selectionCharacterCap)
}

// MARK: - A follow-up (THREAT-MODEL T12, lane A2's review finding 3)

/// A follow-up sends only the typed words and any screenshot, into the
/// conversation the route's engine holds (`PromptBuilder.followUp`), and its
/// manifest says exactly that: no selection, no voice, no
/// action, no earlier turns — the conversation has them already. Checked, as
/// a first turn's is, against the inputs and against the text the follow-up
/// carries. Mutations: a follow-up manifest built as a first turn's; its
/// screenshots dropped; its typed words not reported.
@Test func followUpManifestMatchesWhatAFollowUpSends() throws {
    let image = F.image(app: "FL Studio", title: "Mixer", width: 1_280, height: 800)
    let route = TurnRoute(engine: .chatgpt, model: "gpt-5.5", acceptsImages: true)
    for (prompt, images) in [("and warmer", [image]), ("and warmer", []), ("", [image])] {
        let manifest = PromptBuilder.manifest(followUp: prompt, images: images, route: route, mode: .edit,
                                              appName: "Mail")
        let followUp = PromptBuilder.followUp(prompt: prompt, images: images)
        let user = followUp.user

        // Oracle 1: the inputs.
        #expect(manifest.isFollowUp)
        #expect(manifest.engine == .chatgpt)
        #expect(manifest.model == "gpt-5.5")
        #expect(manifest.hasTypedPrompt == !prompt.isEmpty)
        #expect(manifest.images.count == images.count)

        // Oracle 2: what the follow-up carries — nothing of the first turn's.
        #expect(user.hasPrefix(PromptBuilder.followUpLine))
        for frame in ["<selection>", "<context ", "<earlier ", "<before>", "<after>"] {
            #expect(!user.contains(frame), "\(frame) in a follow-up")
        }
        #expect(manifest.selectionCharacters == 0)
        #expect(manifest.selectionWords == 0)
        #expect(manifest.skillNames.isEmpty)
        #expect(manifest.memoryIDs.isEmpty)
        #expect(manifest.actionTitle == nil)
        #expect(manifest.earlier == nil)
        #expect(manifest.windowTitle == nil)
        #expect(manifest.hasTypedPrompt == (!user.hasSuffix(">") && !user.hasSuffix("\n\n")))
        let sent = try elements("<image ", in: user).map {
            SendManifest.ImageSummary(pixelWidth: try number("width", of: $0), pixelHeight: try number("height", of: $0),
                                      appName: try #require(try attribute("app", of: $0)),
                                      windowTitle: try attribute("title", of: $0))
        }
        #expect(manifest.images == sent, "\(prompt.isEmpty ? "no words" : "words"), \(images.count) image(s)")
        #expect(followUp.images.count == manifest.images.count)
    }

    // A first turn's manifest is not one.
    let first = PromptBuilder.manifest(TurnInputs(mode: .edit, selection: F.selection("See you then."),
                                                  context: F.mail, typedPrompt: "warmer"), route: route)
    #expect(!first.isFollowUp)
}
