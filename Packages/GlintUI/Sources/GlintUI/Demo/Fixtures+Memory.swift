//  Fixtures+Memory.swift — lane M's demo fixtures (M9). A scenario in
//  `PopoverFixtures.Scenario` names a builder here, as `.promptVoiceList`
//  names lane S's, so the two lanes never edit the same lines. Made-up notes
//  only: the render PNGs of the M9 Memory design sign-off draw these
//  (OWNER-CHECKS item 486).

import Foundation
import GlintCore

extension PopoverFixtures {
    /// The memories list as the popover draws it: checked rows, each one
    /// that ⌫ drops (`PanelRow.isChecked`, `isDeletable`), the second linked
    /// from the first.
    static let sampleMemories = PanelList(kind: .memories, title: Copy.Memory.listTitle, rows: [
        PanelRow(id: "0E3F5C2A-6B1D-4F7A-9C2E-1A2B3C4D5E6F", title: "Q3 budget with Ada", isChecked: true,
                 isDeletable: true),
        PanelRow(id: "9A1B2C3D-4E5F-4A6B-8C7D-0E1F2A3B4C5D", title: "Hiring plan",
                 detail: Copy.Memory.linkedFrom("Q3 budget with Ada"), isChecked: true, isDeletable: true),
    ])

    /// A made-up model reply in the draft's contract — read the way a real
    /// one is (`MemoryDraft.parse`), since only that makes a draft.
    static let sampleReply = """
    TITLE: Q3 budget with Ada
    NOTE: Ada wants the Q3 budget review moved to Monday. Hiring stays at two roles.
    PEOPLE: Ada Lovelace
    PROJECTS: Q3 budget
    TOPICS: Hiring
    """

    static func memoryScenario(_ scenario: Scenario) -> SessionModel {
        switch scenario {
        case .promptMemory, .promptMemoryList:
            let session = model(for: .prompt)
            session.memoryControl = MemoryControlState(count: 2)
            if scenario == .promptMemoryList {
                session.focus = .memory
                session.openList(sampleMemories)
            }
            return session
        case .resultMemoryDrafting, .resultMemoryCard, .resultMemoryRefused:
            let session = model(for: .result)
            session.rememberOffer = .draft
            session.beginMemoryDraft(folderName: "Vault")
            if scenario == .resultMemoryCard, case let .success(draft) = MemoryDraft.parse(sampleReply) {
                session.showMemoryDraft(draft)
            }
            if scenario == .resultMemoryRefused { session.refuseMemoryDraft(Copy.Memory.refused(.shape)) }
            return session
        default:
            return model(for: scenario)
        }
    }
}
