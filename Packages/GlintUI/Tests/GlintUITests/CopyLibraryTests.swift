//  CopyLibraryTests.swift — the Library lane's new words (M6a lane L):
//  Settings › Voice's screens, Settings › Actions and onboarding's Your voice,
//  as DESIGN §9.5 carries them, against §9.1.

import Foundation
import Testing
@testable import GlintUI

/// DESIGN §9.1: sentence case, second person, no exclamation marks, no
/// emoji. A file name or a path may open in lowercase.
private func followsTheCopyRules(_ text: String, sourceLocation: SourceLocation = #_sourceLocation) {
    #expect(!text.isEmpty, sourceLocation: sourceLocation)
    #expect(!text.contains("!"), "\(text)", sourceLocation: sourceLocation)
    #expect(!text.unicodeScalars.contains { $0.properties.isEmojiPresentation }, "\(text)",
            sourceLocation: sourceLocation)
    #expect(text.first.map { $0.isUppercase || text.hasPrefix("actions.json") } ?? false, "\(text)",
            sourceLocation: sourceLocation)
    #expect(text != text.uppercased() || text.count < 3, "uppercase is the view's, never the string's: \(text)",
            sourceLocation: sourceLocation)
}

@Test func theSkillsPanesWords() {
    #expect(Copy.Library.backToVoices == "Your skills")
    #expect(Copy.Library.backToSkills == "Skills found")
    #expect(Copy.Library.syncedFolder == "Skills you made on claude.ai appear in ~/.claude/skills/synced after you "
        + "open Claude Code signed in to that account. Import… lists them from there.")
    #expect(Copy.Library.editVoice("Work") == "Edit 'Work'")
    #expect(Copy.Library.readSkill("Mail voice") == "Read 'Mail voice'")
    #expect(Copy.Library.overTheLimit == "Over the limit")
}

/// After an import or a save on Your skills (onboarding research §7.4),
/// naming one or two skills on and counting more (M9).
@Test func theStepSaysWhichSkillsItUses() {
    #expect(Copy.Library.using([]) == nil)
    #expect(Copy.Library.using(["Work"]) == "Using 'Work'")
    #expect(Copy.Library.using(["Work", "Team"]) == "Using 'Work' and 'Team'")
    #expect(Copy.Library.using(["Work", "Team", "Slack"]) == "Using 3 skills")
}

@Test func theActionsPanesWords() {
    #expect(Copy.Library.actionsFileSection == "actions.json")
    #expect(Copy.Library.actionsReadWhen == "Glint reads it when it starts and when you reload. Nothing watches it.")
    #expect(Copy.Library.reportSection == "Report")
    #expect(Copy.Library.visualEditorLater == "A visual editor comes in v1.1.")
}

@Test func theLibrarysWordsFollowTheCopyRules() {
    for text in [
        Copy.Library.backToVoices, Copy.Library.backToSkills, Copy.Library.syncedFolder,
        Copy.Library.editVoice("Work"), Copy.Library.readSkill("Mail"), Copy.Library.overTheLimit,
        Copy.Library.using(["Work"]) ?? "", Copy.Library.actionsFileSection, Copy.Library.actionsReadWhen,
        Copy.Library.reportSection, Copy.Library.visualEditorLater,
    ] {
        followsTheCopyRules(text)
    }
    for sentence in [Copy.Library.syncedFolder, Copy.Library.actionsReadWhen, Copy.Library.visualEditorLater] {
        #expect(sentence.hasSuffix("."), "\(sentence)")
    }
}

/// The questions the pane asks are M5's words, put together for K1's card
/// (`VoiceLeaveRules`).
@Test func theQuestionsAreM5sWords() {
    #expect(VoiceLeaveRules.confirmation(isDirty: true, name: "Work")
        == LeaveConfirmation(sentence: "Discard your changes to 'Work'?", keepTitle: "Keep editing",
                             discardTitle: "Discard"))
    #expect(VoiceLeaveRules.confirmation(isDirty: false, name: "Work") == nil)
    #expect(VoiceLeaveRules.removal(name: "Work")
        == LeaveConfirmation(sentence: "Move 'Work' to the Trash? Glint stops using it. You can put it back "
            + "from the Trash.", keepTitle: "Cancel", discardTitle: "Move to Trash"))
}
