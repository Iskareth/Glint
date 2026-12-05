//  CopyVoicesTests.swift — the voices' strings against DESIGN §9.1 and the
//  exact words lane B stages for DESIGN §9.5.

import Foundation
import GlintCore
import Testing
@testable import GlintUI

/// Every refusal the parser can give, one of each.
private let everyRejection: [VoiceRejection] = [
    .tooLarge(bytes: 70_000), .notText, .noFrontmatter, .frontmatterNotClosed, .unreadableLine(4),
    .duplicateKey("name"), .flowValue(key: "name"), .unsupportedValue(key: "description"),
    .unterminatedQuote(key: "name"), .badEscape(key: "name"), .missingName, .nameNotOneLine,
    .nameTooLong(characters: 70), .descriptionTooLong(characters: 1_100), .emptyGuide,
    .guideTooLong(scalars: 20_031), .hiddenCharacters(.guide, count: 3), .hiddenCharacters(.name, count: 1),
]

private let everyFileError: [OwnerOnlyFileError] = [
    .symlink(path: "/p"), .notADirectory(path: "/p"), .notOwned(path: "/p"), .notARegularFile(path: "/p"),
    .tooLarge(path: "/p", cap: 1), .notFound(path: "/p"), .system(path: "/p", call: "open", errno: 5),
]

/// DESIGN §9.1: sentence case, no exclamation marks, no emoji; a sentence
/// ends with a full stop.
private func followsTheVoiceRules(_ text: String, sourceLocation: SourceLocation = #_sourceLocation) {
    #expect(!text.contains("!"), "\(text)", sourceLocation: sourceLocation)
    #expect(!text.unicodeScalars.contains { $0.properties.isEmojiPresentation }, "\(text)",
            sourceLocation: sourceLocation)
    #expect(text.first.map { $0.isUppercase || $0 == "'" || $0 == "~" } ?? false, "\(text)",
            sourceLocation: sourceLocation)
}

@Test func everyRefusalIsOneSentenceThatQuotesNoText() {
    for rejection in everyRejection {
        let sentence = Copy.Voices.problem(rejection)
        followsTheVoiceRules(sentence)
        #expect(sentence.hasSuffix("."), "\(sentence)")
    }
    for error in everyFileError {
        followsTheVoiceRules(Copy.Voices.reason(.unreadable(error)))
    }
    for reason in [SkillUnreadable.tooLarge, .notARegularFile, .notASkillFile, .tooManyLinks, .unreadable] {
        followsTheVoiceRules(Copy.Voices.unreadableSkill(reason))
    }
}

@Test func theRefusalsSayTheNumbersAndTheCap() {
    #expect(Copy.Voices.problem(.guideTooLong(scalars: 20_031))
        == "The instructions are 20,031 characters. The limit is 20,000, and Glint never shortens them.")
    #expect(Copy.Voices.problem(.hiddenCharacters(.guide, count: 3))
        == "The instructions hold 3 hidden characters — text you can't see that a model would read.")
    #expect(Copy.Voices.problem(.tooLarge(bytes: 200_000)) == "The file is over 128 KB.")
    #expect(Copy.Voices.problem(.descriptionTooLong(characters: 1_600))
        == "The description is 1,600 characters. The limit is 1,536.")
    #expect(Copy.Voices.problem(.hiddenCharacters(.name, count: 1))
        == "The name holds a hidden character — text you can't see that a model would read.")
    #expect(Copy.Voices.problem(.nameTooLong(characters: 70)) == "The name is 70 characters. The limit is 64.")
}

@Test func theCounterIsGroupedLikeTheContextLine() {
    #expect(Copy.Voices.counter(0) == "0 / 20,000")
    #expect(Copy.Voices.counter(20_001) == "20,001 / 20,000")
    #expect(Copy.Skills.budget(12_400) == "12,400 / 30,000")
}

@Test func theListAndImporterStrings() {
    #expect(Copy.Voices.skippedRoot("~/.agents/skills") == "Skipped ~/.agents/skills: it links outside the skill folders.")
    #expect(Copy.Voices.otherFiles(1) == "Includes 1 other file")
    #expect(Copy.Voices.otherFiles(4) == "Includes 4 other files")
    #expect(Copy.Voices.removeTitle("Work") == "Move 'Work' to the Trash?")
    #expect(Copy.Voices.problemRow(VoiceProblem(fileName: "My Voice.md", reason: .badFileName))
        == "My Voice.md — The file name must be lowercase letters, digits and hyphens, ending in .md.")
    for text in [Copy.Voices.empty, Copy.Voices.importIntro, Copy.Voices.syncedHelp, Copy.Voices.previewHeading,
                 Copy.Voices.outsidePreview, Copy.Voices.removeDetail, Copy.Voices.guideHelp,
                 Copy.Voices.onboardingIntro, Copy.Voices.onboardingDetail, Copy.Voices.reloadHelp]
    {
        followsTheVoiceRules(text)
    }
}

@Test func theStarterIsAVoiceTheParserAccepts() {
    let file = VoiceDocument.render(name: Copy.Voices.starterName, summary: "", guide: Copy.Voices.starterGuide)
    #expect((try? VoiceDocument.parse(Data(file.utf8)).get())?.name == "My style")
}

/// M9's words for the skills follow §9.1 too; the refusals say the counts
/// and that nothing is shortened, and the memory row is the owner's
/// disclosure, word for word (PLAN §3.10).
@Test func theSkillsWordsFollowTheRules() {
    let refusals: [SkillBudgetRefusal] = [.tooLongTogether(scalars: 31_204, limit: 30_000),
                                          .skillTooLong(name: "Work", scalars: 20_001, limit: 20_000)]
    var texts = [Copy.Skills.none, Copy.Skills.chooseSkills, Copy.Skills.onSection, Copy.Skills.offSection,
                 Copy.Skills.noneOn, Copy.Skills.orderHelp, Copy.Skills.switchLabel("Work"), Copy.Skills.moveUp("Work"),
                 Copy.Skills.moveDown("Work"), Copy.Skills.onLabel, Copy.Skills.onHelp, Copy.Skills.imported,
                 Copy.Skills.updateHeading, Copy.Skills.update, Copy.Skills.alreadyImported,
                 Copy.Skills.addedName("plain"), Copy.Skills.memoryTitle, Copy.Skills.memoryDisclosure,
                 Copy.Skills.memorySetUp]
    texts += SkillScanner.Root.allCases.map(Copy.Skills.changedUpstream)
    for refusal in refusals {
        texts += [Copy.Skills.switchRefused(refusal), Copy.Skills.overBudgetNow(refusal),
                  Copy.Skills.turnRefused(refusal), Copy.Skills.paneRefused(refusal), Copy.Skills.saveRefused(refusal)]
    }
    for text in texts { followsTheVoiceRules(text) }
    #expect(Copy.Skills.turnRefused(refusals[0]) == "Your skills are 31,204 characters together. The limit is 30,000.")
    #expect(Copy.Skills.paneRefused(refusals[0]).hasSuffix("Glint never shortens a skill."))
    #expect(Copy.Skills.memoryDisclosure == "Memories are notes Glint saves when you ask, in a folder you choose. "
        + "They stay on this Mac unless that folder syncs. When one is relevant, Glint sends it with your request "
        + "and shows it first.")
    #expect(Copy.Skills.controlTitle([]) == nil)
    #expect(Copy.Skills.controlTitle(["Work email"]) == "Work email")
    #expect(Copy.Skills.controlTitle(["Work email", "Team"]) == "2 skills")
    #expect(Copy.Skills.controlValue(["Work email", "Team"]) == "Work email, Team")
    #expect(Copy.Skills.controlValue([]) == "none")
}
