//  ContextWiring.swift — What's sent (M5 lane A2).
//
//  M5 to M9 also held the text around a selection here, read by range when
//  the popover opened; from M10a (D1, THREAT-MODEL T12) none is read or
//  sent, so this holds nothing of the document. What's sent (decision 72,
//  L18) opens from the context
//  line's leading text as an in-panel list of the session's manifest — the
//  turn a typed prompt would send next, or the turn in flight — in sentences
//  that never quote content (`WhatsSent` [UI]). Below an answer, while an
//  engine holds the conversation, that is a follow-up's shape
//  (`SendManifest.isFollowUp`, stage-3 seam 6), from the moment the answer is
//  done (`SessionModel.finishTurn(disclosing:)`, stage-3 review finding 2).

import Foundation
import GlintCore
import GlintUI

@MainActor
final class ContextWiring {
    weak var host: Coordinator?

    /// The context line's leading text was activated: open What's sent. The
    /// control is a stop only while a manifest exists (`SessionModel`), so
    /// without one there is nothing to open.
    func showWhatsSent() {
        guard let session = host?.session, let manifest = session.manifest else { return }
        // M9: why a first turn carries no memory although memory is on. M8:
        // where an act writes, in the Act state; in Prompt, which of the
        // chips on offer goes to another engine than this list names
        // (`WhatsSent.rows`; M8 review, BINDINGS-3).
        session.openList(WhatsSent.list(manifest, memory: session.memoryDisclosure,
                                        act: session.state == .act ? session.actDisclosure : nil,
                                        chips: session.state == .prompt ? session.chips : []))
    }

    /// The popover session ended. Nothing of the document is held here (D1),
    /// so there is nothing to drop; kept as the session's end hook.
    func sessionEnded() {}
}
