//  ClaudeSetupGuide.swift — ENGINES §3.9's Install and Connect, as a value.
//
//  Like the rest of `ClaudeRecipe`, this only states ENGINES in code so a test
//  can pin it; if the two ever disagree, ENGINES is right and this is a bug.
//  A file of its own rather than a few lines in ClaudeRecipe.swift so the
//  setup flow and the spawn recipe can change apart.

import GlintCore

extension ClaudeRecipe {
    /// The official installer and the Homebrew cask, then the provider's own
    /// sign-in (PLAN §4.3). Plain text naming the provider is allowed; its
    /// marks are not (PLAN §11).
    public static let setupGuide = SetupGuide(
        install: [
            .init(caption: "Official installer", text: "curl -fsSL https://claude.ai/install.sh | bash"),
            .init(caption: "Or with Homebrew", text: "brew install --cask claude-code"),
        ],
        // Claude shares the user's own sign-in (PLAN §4.3), so Connect is the
        // provider's command in Terminal, not a flow inside Glint.
        connect: .terminal(.init(caption: "Sign in", text: "claude auth login")),
        signInAssurance: "Sign-in happens in Anthropic's own flow, in Terminal and your browser. "
            + "Glint never sees your password or your token."
    )
}
