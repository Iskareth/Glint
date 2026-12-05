//  VoiceRules.swift — what switching a skill on or off does (M5 lane B's
//  voice pick, DESIGN decision L7; M9 lane S's skills, decision 68), as
//  rules the App only runs (CLAUDE.md pattern 2).
//
//  The skills are part of the system prompt, which is session-level
//  (ARCHITECTURE §3.3): a conversation the model was given under one set of
//  skills is not continued under another. So a change to the skills on — one
//  switched on or off, or two swapped in the order —
//
//  * is remembered, and is what the next turn's snapshot reads;
//  * ends the conversation (`conversationSettingsChanged`), so the next turn
//    starts a new one;
//  * tells the engines the system prompt to warm with (`preferWarmPrompt`);
//  * refreshes What's sent, which names the skills;
//  * and **re-runs nothing** — the answer on screen stays as it is, and ⌘R
//    or `Try again` use the skills on when they are pressed (DESIGN §3's
//    never-list: no automatic re-runs).
//
//  Switching on is **refused** when the skills on with it would be over the
//  budget — 30,000 scalars together (owner, 2026-10-23) — with a sentence,
//  and nothing is dropped to make room (`SkillSelection.set`). The in-panel
//  list **stays open** after a switch, its rows redrawn, so several can be
//  switched in one visit; a held ⏎ or ␣ on a row switches once
//  (`PopoverKeyAction.pickListRow` acts, `KeyMap`). The list does not open
//  while a turn streams: the turn was sent with the skills it was sent with,
//  and a change mid-stream would read as applying to it.

import Foundation
import GlintCore

/// What a change to the skills reaches outside the popover: the App's skills
/// holder (`VoiceWiring`) and, through it, the coordinator and the engines.
@MainActor
public protocol VoiceRulesHost: AnyObject {
    /// Remembers the skills on, in order — what the next turn's snapshot
    /// reads.
    func persistEnabledSkills(_ ids: [VoiceID])
    /// The next turn starts a new conversation (`Coordinator
    /// .conversationSettingsChanged`).
    func conversationSettingsChanged()
    /// The system prompt the engines' next warm process should have:
    /// `PromptBuilder.systemPrompt(skills:)`, with no app hints.
    func preferWarmPrompt(for skills: [Skill])
    /// What's sent, recomputed (`Coordinator.refreshDisclosure`).
    func refreshDisclosure()
}

@MainActor
public enum VoiceRules {
    /// Whether the skills list may open: in the states that draw the skills
    /// control and take a next turn — Prompt, Result and Error — and never
    /// while a turn streams.
    public static func mayOpenList(_ session: SessionModel) -> Bool {
        guard session.showsSkillsControl else { return false }
        switch session.state {
        case .prompt, .result, .error: return true
        // An act carries no skill (M8 §0 step 1).
        case .streaming, .engineMissing, .notice, .act: return false
        }
    }

    /// Opens the skills list in the panel, when it may open; returns whether
    /// it did.
    @discardableResult
    public static func openList(session: SessionModel, selection: SkillSelection) -> Bool {
        guard mayOpenList(session) else { return false }
        session.openList(VoiceMenu.list(selection: selection))
        return true
    }

    public enum Pick: Equatable {
        /// A row that names no skill, or a switch to what already was.
        case unchanged
        /// A turn is streaming: nothing happened.
        case refused
        /// Switching it on would be over the budget: it stays off, and the
        /// list says why.
        case overBudget(SkillBudgetRefusal)
        /// The skills on are these now, in order.
        case changed(to: [VoiceID])
    }

    /// A row of the skills list was chosen: that skill switches on or off,
    /// and the list stays open on the same row.
    @discardableResult
    public static func pick(rowID: String, session: SessionModel, selection: SkillSelection,
                            host: any VoiceRulesHost) -> Pick
    {
        guard mayOpenList(session) else { return .refused }
        guard let id = VoiceID(rowID) else { return .unchanged }
        return set(id, on: !selection.isOn(id), selection: selection, session: session, host: host)
    }

    /// Switches `id` on or off — from the list, from Settings › Skills, or
    /// onboarding's step for a skill it made — unless it already is so.
    @discardableResult
    public static func set(_ id: VoiceID, on: Bool, selection: SkillSelection, session: SessionModel,
                           host: any VoiceRulesHost) -> Pick
    {
        var next = selection
        switch next.set(id, on: on) {
        case .unchanged:
            return .unchanged
        case let .refused(reason):
            // Said in the list — its title, and `Over the limit` on the row,
            // which is VoiceOver's value for it — and not announced: DESIGN
            // §10 allows six announcements and nothing else.
            if session.list?.kind == .skills {
                session.list = VoiceMenu.list(selection: selection, refusal: reason, focusedRowID: id.rawValue)
            } else if let open = session.list, open.kind == .modelEffort {
                // M10a: the model & effort list's Skills section says it on the row.
                session.list = ModelEffortList.replacingSkills(in: open, selection: selection, refusal: reason,
                                                               focusedRowID: ModelEffortList.skillRowID(id.rawValue))
            }
            return .overBudget(reason)
        case .on, .off:
            return change(to: next, from: selection, session: session, host: host, focusing: id.rawValue)
        }
    }

    /// Moves a skill on one place in the order (Settings › Skills): the
    /// first wins where two disagree, so a move is a change to what turns
    /// carry, like a switch.
    @discardableResult
    public static func move(_ id: VoiceID, by offset: Int, selection: SkillSelection, session: SessionModel,
                            host: any VoiceRulesHost) -> Pick
    {
        var next = selection
        guard next.move(id, by: offset) else { return .unchanged }
        return change(to: next, from: selection, session: session, host: host)
    }

    /// The skills on became `next`'s: remembered, the context line and an
    /// open skills list redrawn — on the row switched, or the one it was on —
    /// the conversation ended and the warm prompt re-preferred when what a
    /// turn carries changed, What's sent refreshed.
    private static func change(to next: SkillSelection, from previous: SkillSelection, session: SessionModel,
                               host: any VoiceRulesHost, focusing rowID: String? = nil) -> Pick
    {
        guard next.enabledIDs != previous.enabledIDs else { return .unchanged }
        host.persistEnabledSkills(next.enabledIDs)
        session.skillNames = next.enabled.map(\.name)
        session.voicesExist = next.skillsExist
        if let open = session.list, open.kind == .skills {
            session.list = VoiceMenu.list(selection: next, focusedRowID: rowID ?? open.focusedRow?.id)
        } else if let open = session.list, open.kind == .modelEffort {
            // M10a: the Skills section of the model & effort list, redrawn in
            // place; the model, the effort and the first line stay as drawn.
            session.list = ModelEffortList.replacingSkills(in: open, selection: next,
                                                           focusedRowID: rowID.map(ModelEffortList.skillRowID))
        }
        if next.enabled != previous.enabled {
            host.conversationSettingsChanged()
            host.preferWarmPrompt(for: next.enabled)
        }
        host.refreshDisclosure()
        return .changed(to: next.enabledIDs)
    }

    /// The catalogue was read again — after Glint's own save, import, update
    /// or removal, or the pane's Reload — and the skills on resolved anew.
    /// When the skills a turn would carry are not the ones it carried before
    /// (another guide, another name, one gone), that is a change like a
    /// switch, minus the remembering; either way the context line follows.
    public static func catalogChanged(previous: [Skill], now: [Skill], skillsExist: Bool,
                                      session: SessionModel, host: any VoiceRulesHost)
    {
        session.skillNames = now.map(\.name)
        session.voicesExist = skillsExist
        if previous != now {
            host.conversationSettingsChanged()
            host.preferWarmPrompt(for: now)
        }
        host.refreshDisclosure()
    }

    // MARK: - The importer

    /// The file an Import writes: the candidate's, only once its full preview
    /// is the one on screen (`previewedID`), only when it parses, and only
    /// when it is not imported already — a source already imported shows
    /// once, as imported or as changed upstream, never as a second copy. A
    /// skill outside the folders is importable once the user has had it
    /// read and shown.
    public static func importable(_ candidate: SkillCandidate?, previewedID: String?,
                                  upstream: SkillUpstream = .new) -> SkillFile?
    {
        guard upstream == .new else { return nil }
        return previewed(candidate, previewedID: previewedID)
    }

    /// "Review to update": the new bytes of a skill changed upstream and the
    /// skill they replace — only once their full preview is on screen and
    /// they parse. Never followed on its own: this is what the Update button
    /// writes, and nothing else does.
    public static func updatable(_ candidate: SkillCandidate?, previewedID: String?,
                                 upstream: SkillUpstream) -> (file: SkillFile, replacing: VoiceID)?
    {
        guard case let .changed(id) = upstream, let file = previewed(candidate, previewedID: previewedID)
        else { return nil }
        return (file, id)
    }

    private static func previewed(_ candidate: SkillCandidate?, previewedID: String?) -> SkillFile? {
        guard let candidate, candidate.id == previewedID,
              case let .inside(file) = candidate.state, case .success = file.parsed
        else { return nil }
        return file
    }
}
