//  SetupGuideTests.swift — ENGINES §3.9's Install and Connect commands, pinned
//  where they live. Onboarding's card is tested against a stand-in guide in
//  GlintUI; these are the commands the user actually pastes.

import Foundation
import GlintCore
import Testing
@testable import GlintEngines

/// Pinned verbatim: a typo here sends the user's shell to whoever owns the
/// mistyped name (THREAT-MODEL T10 keeps them compile-time constants).
@Test func theClaudeGuideInstallsWithExactlyTheOfficialCommands() throws {
    let guide = ClaudeRecipe.setupGuide
    #expect(guide.install.map(\.text) == [
        "curl -fsSL https://claude.ai/install.sh | bash",
        "brew install --cask claude-code",
    ])

    // The installer comes over HTTPS from the provider's own host, and curl
    // fails on an HTTP error rather than piping an error page into bash.
    let installer = try #require(guide.install.first?.text)
    let url = try #require(installer.split(separator: " ").first { $0.hasPrefix("https://") })
    let components = try #require(URLComponents(string: String(url)))
    #expect(components.scheme == "https")
    #expect(components.host == "claude.ai")
    #expect(installer.hasPrefix("curl -fsSL "))
}

/// In Terminal, with the provider's own command: Claude shares the user's
/// sign-in (PLAN §4.3), so it never takes the in-app device-code flow that
/// Codex's isolated home needs (PLAN §4.4).
@Test func theClaudeGuideSignsInWithTheProvidersOwnCommand() {
    #expect(ClaudeRecipe.setupGuide.connect == .terminal(.init(caption: "Sign in", text: "claude auth login")))
}

/// The one sentence the Connect panel rests on: the sign-in is the
/// provider's, and Glint never handles a credential (THREAT-MODEL T6).
@Test func theClaudeGuideSaysGlintNeverSeesThePasswordOrToken() {
    let assurance = ClaudeRecipe.setupGuide.signInAssurance
    #expect(assurance.contains("Anthropic's own flow"))
    #expect(assurance.contains("never sees your password or your token"))
}

/// Each engine hands onboarding its own guide; M4 gave Codex one (PLAN §7),
/// which is what turns its "Arrives in a later update" card live.
@Test func eachEngineHasItsOwnSetupGuide() {
    #expect(EngineID.claude.setupGuide == ClaudeRecipe.setupGuide)
    #expect(EngineID.chatgpt.setupGuide == CodexRecipe.setupGuide)
}

/// ENGINES §4.1's two install commands, pinned verbatim (THREAT-MODEL T10):
/// the cask first, as PLAN §4.4 names it, then npm's official package.
@Test func theCodexGuideInstallsWithExactlyTheDocumentedCommands() {
    #expect(CodexRecipe.setupGuide.install.map(\.text) == [
        "brew install --cask codex",
        "npm i -g @openai/codex",
    ])
}

/// Codex signs in inside Glint — its browser sign-in, the device code as the
/// fallback: its isolated `CODEX_HOME` is one no Terminal command signs in
/// (PLAN §4.4).
@Test func theCodexGuideSignsInWithTheInAppDeviceCode() {
    #expect(CodexRecipe.setupGuide.connect == .inApp)
    let assurance = CodexRecipe.setupGuide.signInAssurance
    #expect(assurance.contains("OpenAI's own flow"))
    #expect(assurance.contains("never sees your password or your token"))
}
