//  SetupGuide.swift — how to install an engine's CLI and sign in to it, as
//  onboarding's Choose-your-AI step shows it (PLAN §3.7, §4.3).
//
//  The commands are engine knowledge: ENGINES §3.9 records them beside the
//  spawn flags, and "all provider-specific code stays inside its engine"
//  (PLAN §11, ARCHITECTURE §2.1 rule 2). So GlintEngines supplies each guide —
//  `EngineID.setupGuide`, the one place that says which engine has one — and
//  GlintUI's `EngineSetup` only draws it. The type lives here because both of
//  those modules name it (ARCHITECTURE §2).
//
//  Deliberately not `Codable`. A guide is a compile-time constant in its
//  engine's module, never data that something loaded: a typo in a command
//  sends the user's shell to whoever owns the mistyped domain, and nothing —
//  not even `notices.json` — may change the displayed install command
//  (THREAT-MODEL T10). GlintEngines' `SetupGuideTests` pin each one verbatim.

public struct SetupGuide: Sendable, Equatable {
    /// A command the user copies and pastes into Terminal themselves. Glint
    /// runs none of them, pipes nothing to a shell and writes no `.command`
    /// file (PLAN §4.3).
    public struct Command: Sendable, Equatable, Identifiable {
        /// What the command is for, shown above it.
        public let caption: String
        /// Exactly what goes on the clipboard.
        public let text: String

        public var id: String { text }

        public init(caption: String, text: String) {
            self.caption = caption
            self.text = text
        }
    }

    /// How the user signs in once the CLI is installed — the Connect panel.
    ///
    /// Two shapes, because the two engines' auth layouts differ (PLAN §4.3,
    /// §4.4). Claude shares the user's own sign-in, so Connect is a command
    /// they run in Terminal. Codex runs on layout (b), an isolated
    /// `CODEX_HOME` that no Terminal command signs in, so Connect happens in
    /// Glint: the engine asks the official `codex app-server` to start its
    /// browser sign-in, and Glint opens the page the server returned in the
    /// user's browser on their press — or, as the fallback, a device code,
    /// whose page and code Glint shows (2026-11-29). In neither does Glint
    /// see a password or a token, or drive the browser (PLAN §11,
    /// THREAT-MODEL T6).
    public enum Connect: Sendable, Equatable {
        /// The provider's own sign-in command, run in Terminal and the
        /// browser; Glint sees none of it and learns the result only from the
        /// engine's `status()`.
        case terminal(Command)
        /// The engine's own sign-in inside Glint (`Engine.beginSignIn`
        /// [Engines], `SignInEvent`): its browser sign-in first — the page
        /// opens in the user's browser on their press, and the provider's
        /// binary receives the result on this Mac — and its device code as
        /// the fallback, whose page and code Glint shows and whose page opens
        /// only when the user clicks. Either way the user finishes in their
        /// browser.
        case inApp
    }

    /// The official installer first, then any alternative.
    public let install: [Command]
    /// The Connect panel's flow.
    public let connect: Connect
    /// One sentence under the sign-in: whose flow it is, and that Glint never
    /// sees the password or the token.
    public let signInAssurance: String

    public init(install: [Command], connect: Connect, signInAssurance: String) {
        self.install = install
        self.connect = connect
        self.signInAssurance = signInAssurance
    }
}
