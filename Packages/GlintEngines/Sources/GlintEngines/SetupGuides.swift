//  SetupGuides.swift — which engine has an install and sign-in flow in this
//  build, and what it is.
//
//  The one place outside each engine's own files that branches on which
//  provider an engine is, and it is inside GlintEngines on purpose
//  (ARCHITECTURE §2.1 rule 2): onboarding draws whatever guide it is handed and
//  never knows a provider's commands itself.

import GlintCore

extension EngineID {
    /// The engine's install and sign-in guide, or `nil` when this build ships
    /// no setup flow for it. `nil` is what makes onboarding's card say
    /// "Arrives in a later update" and its poll leave the engine alone; since
    /// M4 brought `CodexEngine` (PLAN §7) both engines have one, and the
    /// optional stays for the engines after v1 (PLAN §3.6).
    public var setupGuide: SetupGuide? {
        switch self {
        case .claude: ClaudeRecipe.setupGuide
        case .chatgpt: CodexRecipe.setupGuide
        }
    }
}
