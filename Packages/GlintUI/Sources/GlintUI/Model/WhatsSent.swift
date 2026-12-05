//  WhatsSent.swift — the What's sent list (DESIGN decision 72, L18 of the M5
//  plan; THREAT-MODEL T12).
//
//  The context line's leading text opens it: an in-panel list, one plain
//  sentence a row, of what a turn sends and where — the engine and model, the
//  app and window, how much selected text, the skills, any memories (M9),
//  the action, any screenshot and any earlier turns — and,
//  last, what is never
//  sent. It is drawn from a `SendManifest` [Core], which `PromptBuilder` makes
//  from the same `TurnInputs` as a first turn's request, so for a first turn
//  the list cannot say something the envelope does not do. A follow-up sends
//  only the typed words and any screenshot (`PromptBuilder.followUp`), and
//  its manifest has that shape (`SendManifest.isFollowUp`, stage-3 seam 6):
//  the list then says where it goes, `Only what you type or draw, into the
//  conversation`, and any screenshot. The manifest holds counts and names
//  only, and so does every row: a row never quotes the selection, a prompt or
//  an answer. From M10a (D1) no text around the selection is sent, so there
//  is no row for it (`WhatsSentTests.noRowSpeaksOfTextAroundTheSelection`).

import Foundation
import GlintCore

public enum WhatsSent {
    /// One disabled row per sentence, in a fixed order. Rows are disclosures:
    /// there is nothing to choose, so ⏎ on one does nothing (DESIGN §4.3).
    ///
    /// `memory` says why a first turn carries no memory although memory is
    /// on (M9 lane M); a turn that carries some says how many, from the
    /// manifest, and never which (T12).
    ///
    /// `act` is where an act writes (M8): its values turn's manifest, then
    /// `Writes to: <label> (<tool>)` after the action's row.
    ///
    /// `chips` are the chips on offer: the list describes a typed prompt, so
    /// a chip bound to a tool that runs on another engine than the route —
    /// its values turn goes to its binding's, whatever is selected — says so
    /// last, by its title (the M8 review's BINDINGS-3; DESIGN decision 196).
    public static func rows(_ manifest: SendManifest, memory: MemoryDisclosure? = nil,
                            act: ActDisclosure? = nil, chips: [ChipItem] = []) -> [PanelRow]
    {
        if manifest.isFollowUp { return followUpRows(manifest) }
        var sentences: [(id: String, text: String)] = [
            ("route", Copy.Context.route(engine: manifest.engine, model: manifest.model)),
            ("source", Copy.Context.source(app: manifest.appName, title: manifest.windowTitle)),
            ("selection", selection(manifest)),
            // M9's seam names the rows by what they will hold — `skills`,
            // then `memories` — and lane S and lane M give them their
            // sentences: every skill the system prompt frames, by name and
            // in the order sent.
            ("skills", Copy.Context.skills(manifest.skillNames)),
        ]
        if !manifest.memoryIDs.isEmpty {
            sentences.append(("memories", Copy.Memory.sent(manifest.memoryIDs.count)))
        } else if let memory {
            switch memory {
            case .noneRelevant: sentences.append(("memories", Copy.Memory.noneRelevant))
            case let .notSent(reason): sentences.append(("memories", reason))
            }
        }
        if let action = manifest.actionTitle {
            sentences.append(("action", Copy.Context.action(action)))
        }
        if let act {
            // An act conversation names the connections Claude can use; a
            // bound chip where it writes.
            sentences.append(("writes", act.tool.isEmpty ? Copy.Context.canUse(connections: act.label, reach: act.reach, engine: act.engine)
                : Copy.Context.writesTo(label: act.label, tool: act.tool)))
        }
        sentences += screenshots(manifest)
        if let earlier = manifest.earlier {
            sentences.append(("earlier", Copy.Context.earlier(
                turns: earlier.included, conversation: earlier.title, omitted: earlier.omitted,
                shortened: earlier.shortened != nil
            )))
        }
        for chip in chips where chip.actLabel != nil {
            guard let engine = chip.engineName, engine != Copy.label(manifest.engine) else { continue }
            sentences.append(("bound-\(chip.id)", Copy.Context.boundChip(title: chip.title, engine: engine)))
        }
        sentences.append(("never", Copy.Context.neverSent))
        return sentences.map { PanelRow(id: $0.id, title: $0.text, isEnabled: false) }
    }

    /// A follow-up (`SendManifest.isFollowUp`): where it goes, the words,
    /// any screenshot and what is never sent. The selection, the skills and
    /// the source went with the conversation's first turn
    /// and are not sent again, so they have no row.
    private static func followUpRows(_ manifest: SendManifest) -> [PanelRow] {
        var sentences: [(id: String, text: String)] = [
            ("route", Copy.Context.route(engine: manifest.engine, model: manifest.model)),
            ("followUp", Copy.Context.followUp),
        ]
        sentences += screenshots(manifest)
        sentences.append(("never", Copy.Context.neverSent))
        return sentences.map { PanelRow(id: $0.id, title: $0.text, isEnabled: false) }
    }

    private static func screenshots(_ manifest: SendManifest) -> [(id: String, text: String)] {
        manifest.images.enumerated().map { index, image in
            ("screenshot-\(index)", Copy.Context.screenshot(
                width: image.pixelWidth, height: image.pixelHeight, app: image.appName, title: image.windowTitle
            ))
        }
    }

    /// The What's sent list for `manifest`.
    public static func list(_ manifest: SendManifest, memory: MemoryDisclosure? = nil,
                            act: ActDisclosure? = nil, chips: [ChipItem] = []) -> PanelList
    {
        PanelList(kind: .whatsSent, rows: rows(manifest, memory: memory, act: act, chips: chips))
    }

    private static func selection(_ manifest: SendManifest) -> String {
        guard manifest.selectionCharacters > 0 else { return Copy.Context.noSelectedText }
        let summary = SelectionSummary(wordCount: manifest.selectionWords,
                                       characterCount: manifest.selectionCharacters,
                                       appName: manifest.appName, windowTitle: nil,
                                       wasTruncated: manifest.selectionWasTruncated)
        var line = Copy.Context.selectedText(summary.countPhrase)
        if manifest.selectionWasTruncated { line += Copy.Context.truncated }
        return line
    }
}
