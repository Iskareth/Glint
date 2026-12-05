//  MemoryRules.swift — what the popover shows of memory, and what ⌘S may do,
//  as tested values (M9 lane M; DESIGN decisions 216–218). `MemoryWiring`
//  [App] runs them and decides nothing.
//
//  **First turn only, from what the user sees.** The memories a first turn
//  carries are picked when the popover opens (`MemoryIndex.pick` [Core]),
//  shown as `Memory · n` on the context line and named in its list, and sent
//  exactly as shown when the first turn goes: a memory the user drops with
//  ⌫ is never replaced, and in Ask or Compose nothing is picked again once
//  something is shown (`requeriesWhileTyping`). A follow-up carries none. A
//  repeat — ⌘R, `Try again`, the other engine, `Send without screenshot` —
//  sends again only what is still usable at the press: memory still on, and
//  no tombstone since (`stillSendable`).

import Foundation
import GlintCore

/// What What's sent says of memory on a first turn that carries none,
/// although memory is on.
public enum MemoryDisclosure: Sendable, Equatable {
    /// Nothing was relevant: `No memory relevant to this`.
    case noneRelevant
    /// The folder is not ready, in the reason's words.
    case notSent(String)
}

public enum MemoryRules {
    /// `Memory · n` for the memories shown, or no control with none.
    public static func control(for picks: [MemoryPick]) -> MemoryControlState? {
        picks.isEmpty ? nil
            : MemoryControlState(notes: picks.map { .init(id: $0.id.uuidString, title: $0.memory.title) })
    }

    /// The in-panel list of the memories the first turn sends: a checked row
    /// each, named, ⌫ drops one (`PanelRow.isDeletable`, its `⌫` hint),
    /// nothing to pick. From M10a the memory icon opens it, and its first
    /// line says how many go along (the glass probe's).
    public static func list(_ picks: [MemoryPick]) -> PanelList {
        PanelList(kind: .memories, title: Copy.Lists.memoryHeader(count: picks.count), rows: picks.map { pick in
            let linkedTitle = pick.linkedFrom.flatMap { id in picks.first { $0.id == id }?.memory.title }
            return PanelRow(id: pick.id.uuidString, title: pick.memory.title,
                            detail: linkedTitle.map(Copy.Memory.linkedFrom), isChecked: true, isEnabled: true,
                            isDeletable: true, hint: Copy.Lists.deleteKey)
        })
    }

    /// The memories shown, less the one dropped — never another in its
    /// place.
    public static func dropping(_ rowID: String, from picks: [MemoryPick]) -> [MemoryPick] {
        picks.filter { $0.id.uuidString != rowID }
    }

    /// What a first turn carries: the memories shown, while the first turn
    /// has not gone — Prompt — and none otherwise.
    public static func firstTurnMemories(_ picks: [MemoryPick], state: PopoverState) -> [MemoryRef] {
        state == .prompt ? picks.map(\.ref) : []
    }

    /// Whether typing in an empty-selection popover — Ask, Compose — may
    /// pick memories again: only while none are shown and none was dropped,
    /// so a memory on screen is never swapped for another.
    public static func requeriesWhileTyping(shown: [MemoryPick], dropped: Set<UUID>, hasSelection: Bool) -> Bool {
        !hasSelection && shown.isEmpty && dropped.isEmpty
    }

    /// What of a turn's memories a repeat may send again, at the press:
    /// none with memory off or the folder not ready, and never one
    /// forgotten since — `isUsable` is the catalog's word, read now.
    public static func stillSendable(_ memories: [MemoryRef], memoryOn: Bool, folderReady: Bool,
                                     isUsable: (UUID) -> Bool) -> [MemoryRef]
    {
        guard memoryOn, folderReady else { return [] }
        return memories.filter { memory in UUID(uuidString: memory.id).map(isUsable) ?? false }
    }

    /// What ⌘S does on the answer on screen. Offered only while the engine
    /// holds the conversation and the answer is not a recalled one; then a
    /// draft when memory is on and its folder ready, one sentence when not.
    public static func offer(conversationHeld: Bool, recalled: Bool, memoryOn: Bool, folderReady: Bool)
        -> RememberOffer
    {
        guard conversationHeld, !recalled else { return .none }
        return memoryOn && folderReady ? .draft : .unavailable
    }

    /// The sentence ⌘S says when it cannot draft.
    public static func unavailableSentence(memoryOn: Bool) -> String {
        memoryOn ? Copy.Memory.folderNotReady : Copy.Memory.memoryOff
    }

    /// What What's sent says of memory for a first turn that carries none:
    /// nothing with memory off, the folder's reason when it is not ready or
    /// its last read failed, and `No memory relevant to this` otherwise.
    public static func disclosure(memoryOn: Bool, folder: MemoryFolderState, readFailed: Bool = false)
        -> MemoryDisclosure?
    {
        guard memoryOn, folder != .notChosen else { return nil }
        if let reason = Copy.Memory.notSent(folder) { return .notSent(reason) }
        if readFailed { return .notSent(Copy.Memory.notRead) }
        return .noneRelevant
    }

    /// The draft's reply, as the card takes it: a draft, or the sentence of
    /// its refusal.
    public static func card(for reply: String) -> Result<MemoryDraft.Draft, MemoryDraftRefused> {
        MemoryDraft.parse(reply).mapError { MemoryDraftRefused(sentence: Copy.Memory.refused($0)) }
    }
}

/// A draft the card refuses, in the sentence it says.
public struct MemoryDraftRefused: Error, Sendable, Equatable {
    public let sentence: String
}
