//  ActionTemplateTests.swift — an action's template: its placeholders, the
//  fixed references they expand to, and every template refused (PLAN §3.4;
//  THREAT-MODEL T15; M5 lane A1).

import Foundation
import Testing
@testable import GlintCore

private func parsed(_ source: String) -> ActionTemplate? {
    try? ActionTemplate.parse(source).get()
}

private func problems(_ source: String) -> [ActionTemplateProblem] {
    guard case let .failure(failure) = ActionTemplate.parse(source) else { return [] }
    return failure.problems
}

// MARK: - Placeholders

@Test func placeholdersAndDoubledBracesParse() throws {
    let template = try #require(parsed("Say {{hi}} to {selection} in {language}, near {context}."))
    #expect(template.segments == [
        .text("Say {hi} to "), .selection, .text(" in "), .language, .text(", near "), .context, .text("."),
    ])
    #expect(template.usesSelection)
    #expect(template.usesContext)
    #expect(template.usesLanguage)
    #expect(try #require(parsed("Fix it.")).usesSelection == false)
}

/// What a file says is what Reveal writes back: literal braces stay doubled.
@Test func aTemplateWritesBackAsItWasWritten() throws {
    for source in ["Say {{hi}} to {selection}.", "{{{selection}}}", "{language}", "No placeholders at all."] {
        let template = try #require(parsed(source))
        #expect(template.source == source)
        #expect(parsed(template.source) == template)
    }
}

// MARK: - Expansion

/// A placeholder is a reference to the frame that holds the text, never the
/// text: `expand` is given no selection, context or window title, so an
/// instruction cannot carry them however it is written (PLAN §4.5).
/// Mutation: expand `{selection}` to the literal `{selection}`.
@Test func expansionOutputsAreFixedReferences() throws {
    let template = try #require(parsed("Polish {selection}, as {context} reads, in {language}."))
    let instruction = template.expand(title: "Polish", language: "Swedish")
    #expect(instruction.title == "Polish")
    #expect(instruction.text == "Polish the selected text (in the selection block), as the surrounding text "
        + "(in the context block) reads, in Swedish.")
    #expect(ActionTemplate.selectionReference == "the selected text (in the selection block)")
    #expect(ActionTemplate.contextReference == "the surrounding text (in the context block)")
}

/// The references name their frames without angle brackets. An instruction
/// is data inside the envelope, so a tag written there is disarmed with a
/// zero-width space — the model would read `<​selection>`, a frame that is
/// not there (lead note, 2026-10-08). Mutation: write `<selection>` in the
/// reference.
@Test func referencesNameTheirFramesWithoutATag() {
    for reference in [ActionTemplate.selectionReference, ActionTemplate.contextReference] {
        #expect(!reference.contains("<"))
        #expect(!reference.contains(">"))
        #expect(PromptBuilder.enclosed(reference) == reference)
    }
}

/// A chip's instruction reaches the model as the template says, once, before
/// the context and the selection — and the selection is in its own frame,
/// once (`selectionAppearsExactlyOnce`, S1).
@Test func aChipsInstructionTravelsUnchangedThroughTheEnvelope() throws {
    let template = try #require(parsed("Polish {selection}. Keep its meaning."))
    let instruction = template.expand(title: "Polish", language: "English")
    let inputs = TurnInputs(mode: .edit, selection: TurnFixture.selection("See you then."), context: TurnFixture.mail,
                            instruction: instruction)
    let user = PromptBuilder.request(inputs, route: TurnFixture.claude).user
    #expect(user == """
    \(PromptBuilder.instructionLine)

    Polish the selected text (in the selection block). Keep its meaning.

    <context app="Mail" mode="edit" title="Re: Q3 budget"></context>
    <selection>
    See you then.
    </selection>
    """)
    #expect(user.components(separatedBy: "See you then.").count == 2)
}

// MARK: - Refusals

@Test func anUnknownPlaceholderIsRefused() {
    #expect(problems("Polish {text}.") == [.unknownPlaceholder(at: 7)])
    #expect(problems("{Selection}") == [.unknownPlaceholder(at: 0)])
    #expect(problems("{ selection }") == [.unknownPlaceholder(at: 0)])
    #expect(problems("{}") == [.unknownPlaceholder(at: 0)])
}

@Test func anUnbalancedBraceIsRefused() {
    #expect(problems("Polish {selection") == [.unbalancedBrace(at: 7)])
    #expect(problems("Polish selection}") == [.unbalancedBrace(at: 16)])
    #expect(problems("{a{selection}") == [.unbalancedBrace(at: 0)])
    #expect(problems("}") == [.unbalancedBrace(at: 0)])
}

/// Every frame tag Glint writes, opened or closed, in any case: a template
/// that could close `<selection>` could make the model read what follows as
/// the selection, or the selection as an instruction.
@Test func everyProtectedTagIsRefusedInAnyCase() {
    for tag in PromptBuilder.protectedTags {
        let mixed = String(tag.enumerated().map { $0.offset.isMultiple(of: 2) ? Character($0.element.uppercased())
            : $0.element })
        for source in ["Text <\(tag)> here.", "Text </\(tag)> here.", "Text <\(mixed) a=\"1\">", "</\(mixed)>"] {
            #expect(problems(source) == [.protectedTag(tag)], "\(source)")
        }
    }
    // A comparison or an arrow is not a tag.
    #expect(problems("Keep it < 50 words -> short.").isEmpty)
}

@Test func hiddenCharactersAreRefused() {
    #expect(problems("Polish\u{200B} {selection}") == [.hiddenCharacters(count: 1)])
    #expect(problems("Hi\u{E0049}\u{E0047} {selection}") == [.hiddenCharacters(count: 2)])
    #expect(problems("Polish \u{202E}{selection}") == [.hiddenCharacters(count: 1)])
    // A ZWJ emoji and a newline are text.
    #expect(problems("Polish 👨‍👩‍👧 {selection}\nKeep it.").isEmpty)
}

/// Every problem is reported, not only the first.
@Test func everyProblemIsReported() {
    #expect(problems("{x} <voice> {selection") == [
        .protectedTag("voice"), .unknownPlaceholder(at: 0), .unbalancedBrace(at: 12),
    ])
}

/// M9's seam adds `skill` and `memory` to the frames no template may name
/// (`PromptBuilder.protectedTags`), so a template that opens or closes
/// either is refused — and, loading being all or nothing, one such template
/// stops its whole file. So the shipped defaults and an ordinary file are
/// held to load still, and the words in prose are not tags.
@Test func theSeamsFramesAreRefusedAndOrdinaryFilesStillLoad() {
    #expect(problems("Polish {selection} <memory>") == [.protectedTag("memory")])
    #expect(problems("</Skill> {selection}") == [.protectedTag("skill")])
    #expect(problems("<MEMORY id=\"1\"><skill name=\"x\"> {selection}")
        == [.protectedTag("skill"), .protectedTag("memory")])
    #expect(problems("Use my skills and what you remember of my memory to polish {selection}.").isEmpty)

    let refused = ActionsJSON.parse([ActionsJSON.action(), ActionsJSON.action(id: "recall", title: "Recall",
                                                                               prompt: "Use <memory> on {selection}.")])
    #expect(refused.actions.isEmpty, "a file with a template naming <memory> loaded")
    #expect(!refused.errors.isEmpty)

    #expect(ActionsFile.parse(ActionsFile.encode(ActionDefaults.actions)).errors.isEmpty,
            "the shipped defaults no longer load")
    let typical = ActionsJSON.parse([
        ActionsJSON.action(),
        ActionsJSON.action(id: "reply", title: "Reply", modes: ["read"],
                           prompt: "Reply to {selection} in {language}, using my usual skills."),
        ActionsJSON.action(id: "continue", title: "Continue", modes: ["compose"],
                           prompt: "Continue the text before the caret: {context}"),
    ])
    #expect(typical.errors.isEmpty, "\(typical.errors)")
    #expect(typical.actions.count == 3)
}

// MARK: - {language}

/// The first preferred language, in English, with its script when the
/// identifier names one and never its region (DESIGN decision L20).
/// Mutation: name the whole identifier (`localizedString(forIdentifier:)`).
@Test func languageNameDropsTheRegion() {
    #expect(ActionLanguage.englishName(preferredLanguages: ["sv-SE"]) == "Swedish")
    #expect(ActionLanguage.englishName(preferredLanguages: ["en-SE", "sv-SE"]) == "English")
    #expect(ActionLanguage.englishName(preferredLanguages: ["en_GB"]) == "English")
    #expect(ActionLanguage.englishName(preferredLanguages: ["de"]) == "German")
    #expect(ActionLanguage.englishName(preferredLanguages: ["zh-Hant-TW"]) == "Chinese, Traditional")
}

@Test func withNoLanguageItIsEnglish() {
    #expect(ActionLanguage.englishName(preferredLanguages: []) == "English")
    #expect(ActionLanguage.englishName(preferredLanguages: [""]) == "English")
}
