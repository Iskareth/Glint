//  ActionDefaults.swift — the actions Glint ships (DESIGN §5, M5 lane A1).
//
//  In DESIGN §5's order, which is the order ⌘1…⌘5 address them: Read —
//  Reply, Summarize, Explain, Action items, Translate; Edit — Polish, Shorter,
//  Friendlier, More formal, Fix grammar, Translate; Compose — Draft…; Ask —
//  none. M5's `Continue writing` went with D1 in M10a: it continued the text
//  around the caret, which Glint no longer reads. Translate is **one** action offered in Read
//  and in Edit, so it answers by the mode's own ⏎: Copy in Read, Replace in
//  Edit. No default names an `output` or a `model`.
//
//  They are built in: with no `actions.json` these are the actions, and
//  Reveal writes exactly them (`ActionsFile.encode`) when it has to create
//  the file (DESIGN decision L17). Each template is parsed here like any
//  file's, so a default that broke the validator could never load quietly —
//  `ActionDefaultsTests` round-trips the set through `encode` and `parse`.

import Foundation

public enum ActionDefaults {
    public static let actions: [Action] = specs.compactMap(\.action)

    private struct Spec {
        let id: String
        let title: String
        let symbol: String
        let modes: [Mode]
        let prompt: String

        var action: Action? {
            guard case let .success(template) = ActionTemplate.parse(prompt) else { return nil }
            return Action(id: id, title: title, symbol: symbol, modes: modes, template: template)
        }
    }

    private static let specs: [Spec] = [
        // Read
        Spec(id: "reply", title: "Reply", symbol: "arrowshape.turn.up.left", modes: [.read],
             prompt: "Write a reply to {selection}. Write only the reply."),
        Spec(id: "summarize", title: "Summarize", symbol: "text.append", modes: [.read],
             prompt: "Summarize {selection}. Keep what matters and leave out the rest."),
        Spec(id: "explain", title: "Explain", symbol: "questionmark.bubble", modes: [.read],
             prompt: "Explain {selection} in plain words."),
        Spec(id: "action-items", title: "Action items", symbol: "checklist", modes: [.read],
             prompt: "List the action items in {selection}, one per line, each with its owner and date when "
                 + "the text gives them."),
        // Edit
        Spec(id: "polish", title: "Polish", symbol: "wand.and.stars", modes: [.edit],
             prompt: "Polish {selection}: fix grammar, spelling and flow, and keep its meaning, tone and length."),
        Spec(id: "shorter", title: "Shorter", symbol: "arrow.down.right.and.arrow.up.left", modes: [.edit],
             prompt: "Make {selection} shorter. Keep its meaning and tone."),
        Spec(id: "friendlier", title: "Friendlier", symbol: "face.smiling", modes: [.edit],
             prompt: "Make {selection} sound friendlier. Keep its meaning."),
        Spec(id: "more-formal", title: "More formal", symbol: "briefcase", modes: [.edit],
             prompt: "Make {selection} more formal. Keep its meaning."),
        Spec(id: "fix-grammar", title: "Fix grammar", symbol: "checkmark.circle", modes: [.edit],
             prompt: "Fix the grammar and spelling in {selection}. Change nothing else."),
        // Read and Edit: last in both, as DESIGN §5 lists it.
        Spec(id: "translate", title: "Translate", symbol: "character.bubble", modes: [.read, .edit],
             prompt: "Translate {selection} into {language}, unless the user names another language below. "
                 + "Keep line breaks."),
        // Compose
        Spec(id: "draft", title: "Draft…", symbol: "square.and.pencil", modes: [.compose],
             prompt: "Write what the user asks for below, ready to go where they are writing. If they ask for "
                 + "nothing, write a short first draft that suits the app and window named in the context block."),
    ]

    /// How many specs there are, so a test can see that none failed to parse.
    static var specCount: Int { specs.count }
}
