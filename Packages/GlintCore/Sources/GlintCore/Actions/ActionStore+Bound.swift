//  ActionStore+Bound.swift — an action bound to a tool, written into
//  `actions.json` by Settings › Actions' "Connect an action to a tool" (M8
//  lane C; DESIGN decision 195).
//
//  The store's one write besides Reveal's defaults, and as careful:
//
//    · **Only over a file that loads clean.** The file is read again first;
//      one with any error — the user may be in the middle of editing it — is
//      never written over.
//    · **Only what reads back whole.** The new list is encoded
//      (`ActionsFile.encode`, whose binding keys are lane B's) and parsed
//      again before anything touches the disk; unless every action reads back
//      as it was — the new one with its binding exactly — nothing is written.
//      A binding the encoder dropped would otherwise land as a plain text
//      action that never acts, under a title that says it does.
//    · **Atomically and owner-only**, as Reveal writes, then loaded, so the
//      report and the chips follow.
//
//  The action takes the binding's chip title, a fresh id made from it, the
//  Read and Edit modes — where there is a selection to write from — the
//  binding's engine as its `model` (`"claude"`: the values turn runs there
//  whatever is selected), and a fixed prompt that is never sent: an act's
//  values turn is built from the binding alone
//  (`PromptBuilder.actValuesRequest`).

import Foundation

/// Why a bound action was not written. Nothing was.
public enum ActionsWriteFailure: Error, Sendable, Equatable {
    /// The file on disk has errors: the user's edits are not written over.
    case fileHasProblems
    /// The encoding would not read back with the binding whole.
    case bindingNotKept
    /// The write itself failed.
    case couldNotWrite
}

extension ActionStore {
    /// The prompt a bound action carries in the file. Never sent: it keeps
    /// the action valid where `actions.json` requires one.
    public static let boundActionPrompt = "Act with the bound tool on {selection}."

    /// The modes a bound action is offered in: where there is a selection.
    public static let boundActionModes: [Mode] = [.read, .edit]

    /// Writes `binding` as a new action titled `title`, and loads the file.
    /// The new action, as it reads back.
    @discardableResult
    public func addBound(title: String, binding: ActBinding) throws(ActionsWriteFailure) -> Action {
        // The file as it is now, and nothing written over one with errors.
        let loaded = load()
        guard loaded.errors.isEmpty else { throw .fileHasProblems }
        guard case let .success(template) = ActionTemplate.parse(Self.boundActionPrompt) else {
            throw .bindingNotKept
        }
        // Pinned to the binding's engine — Claude, which the values turn runs
        // on whatever is selected — so the file says where the selection
        // goes, as a pinned action's does (the M8 review's BINDINGS-3).
        let action = Action(id: Self.freshID(for: title, taken: Set(actions.map(\.id))), title: title,
                            modes: Self.boundActionModes, template: template,
                            pin: EnginePin(engine: binding.engine, model: nil), actBinding: binding)
        let list = actions + [action]
        let data = ActionsFile.encode(list)
        // What would be written must read back as it is: every action, the
        // new one's binding whole.
        let readBack = ActionsFile.parse(data)
        guard readBack.errors.isEmpty, readBack.actions == list else { throw .bindingNotKept }
        do {
            try files.createDirectoryIfMissing(folder)
            try files.writeAtomically(data, to: file)
        } catch {
            throw .couldNotWrite
        }
        load()
        return action
    }

    /// `file-in-linear`, or `file-in-linear-2` when that is taken: the
    /// title's letters and digits, lower-cased, runs of anything else as one
    /// hyphen, at most `ActionsFile.maxIDLength`; `act` when nothing is left.
    static func freshID(for title: String, taken: Set<String>) -> String {
        var slug = ""
        for scalar in title.lowercased().unicodeScalars {
            if ("a" ... "z").contains(scalar) || ("0" ... "9").contains(scalar) {
                slug.unicodeScalars.append(scalar)
            } else if !slug.isEmpty, !slug.hasSuffix("-") {
                slug += "-"
            }
        }
        while slug.hasSuffix("-") { slug.removeLast() }
        let base = String((slug.isEmpty ? "act" : slug).prefix(ActionsFile.maxIDLength - 4))
        guard taken.contains(base) else { return base }
        var number = 2
        while taken.contains("\(base)-\(number)") { number += 1 }
        return "\(base)-\(number)"
    }
}
