//  EngineFoldersTests.swift — the engines keep their folders where Settings ›
//  Privacy says they are (M6a, stage 3).
//
//  Settings › Privacy's `On this Mac` (`StoredLocation` [UI]) reveals the
//  system prompt, Codex's files and the working folders by GlintCore's names
//  (`SupportDirectory`); GlintUI cannot see the recipes, so this side holds
//  the recipes to the same names, in Glint's own support folder.

import Foundation
import GlintCore
import Testing
@testable import GlintEngines

@Test func claudesFoldersAreTheOnesPrivacyNames() {
    let paths = ClaudeRecipe.Paths.applicationSupport
    #expect(paths.support == SupportDirectory.glint)
    #expect(paths.workingDirectory == SupportDirectory.subfolder(SupportDirectory.claudeWorkingFolder))
    #expect(paths.systemPrompt == SupportDirectory.subfolder(SupportDirectory.promptsFolder)
        .appendingPathComponent(SupportDirectory.systemPromptFile, isDirectory: false))
}

@Test func codexsFoldersAreTheOnesPrivacyNames() {
    let paths = CodexRecipe.Paths.applicationSupport
    #expect(paths.support == SupportDirectory.glint)
    #expect(paths.codexHome == SupportDirectory.subfolder(SupportDirectory.codexHome))
    #expect(paths.workingDirectory == SupportDirectory.subfolder(SupportDirectory.codexWorkingFolder))
    #expect(paths.home == SupportDirectory.subfolder(SupportDirectory.codexRoot))
}
