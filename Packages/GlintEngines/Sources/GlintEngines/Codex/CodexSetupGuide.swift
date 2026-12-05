//  CodexSetupGuide.swift — ENGINES §4.1's Install and PLAN §4.4's Connect, as
//  a value.
//
//  Like the rest of `CodexRecipe`, this only states the docs in code so a
//  test can pin it; if the two ever disagree, the docs are right and this is
//  a bug. A file of its own, as Claude's is, so the setup flow and the spawn
//  recipe can change apart.

import GlintCore

extension CodexRecipe {
    /// The Homebrew cask, then npm (ENGINES §4.1; PLAN §4.4 names them in this
    /// order). Neither pins the tested version: a cask command cannot, and
    /// whether the npm one should is the owner's call (ENGINES §4.6 item 1).
    /// Connect happens in Glint, not in Terminal: Codex runs on layout (b),
    /// an isolated `CODEX_HOME` no Terminal command signs in, so the engine
    /// asks its own `codex app-server` to start its browser sign-in — or, as
    /// the fallback, for a device code (PLAN §4.4, 2026-11-29). Plain text
    /// naming the provider is allowed; its marks are not (PLAN §11).
    public static let setupGuide = SetupGuide(
        install: [
            .init(caption: "With Homebrew", text: "brew install --cask codex"),
            .init(caption: "Or with npm", text: "npm i -g @openai/codex"),
        ],
        connect: .inApp,
        // The sentence lane C's card was drawn with (GlintUIDemo's stand-in),
        // so the rendered card and the shipped one read the same.
        signInAssurance: "Sign-in happens in OpenAI's own flow, in your browser. "
            + "Glint never sees your password or your token."
    )
}
