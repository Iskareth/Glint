//  VoiceEditorModel.swift — the voice editor (M5 lane B; since M6a in
//  Settings › Skills and onboarding's Your skills).
//
//  The editor writes the file the parser reads, so it is judged by the
//  parser: its problems are the parser's refusal of what Save would write
//  (`VoiceDocument.render`), and Save is offered only when that parses. The
//  live counter is `VoiceLimits.guideLength` over the guide normalised as the
//  parser normalises it — the one count both use — so it reads 20,001 exactly
//  when the parser refuses, an emoji counting as the several scalars it is.

import Foundation
import GlintCore
import Observation

@MainActor
@Observable
public final class VoiceEditorModel {
    /// The voice being edited; `nil` for a new one.
    public private(set) var voiceID: VoiceID?
    public var name: String
    public var summary: String
    public var guide: String
    /// What was last saved — or loaded — to compare with; `nil` for a new
    /// voice, which is unsaved until it is saved.
    private var saved: (name: String, summary: String, guide: String)?

    /// Editing an existing voice.
    public init(voice: Voice) {
        voiceID = voice.id
        name = voice.name
        summary = voice.summary
        guide = voice.guide
        saved = (voice.name, voice.summary, voice.guide)
    }

    /// A new voice, from the starter template: PLAN §3.5's headings.
    public init() {
        voiceID = nil
        name = Copy.Voices.starterName
        summary = ""
        guide = Copy.Voices.starterGuide
        saved = nil
    }

    // MARK: - Derived

    /// Unsaved changes: a new voice always, an existing one once a field
    /// differs from what was loaded or saved.
    public var isDirty: Bool {
        guard let saved else { return true }
        return saved.name != name || saved.summary != summary || saved.guide != guide
    }

    /// The guide's length as the parser counts it.
    public var guideLength: Int {
        VoiceLimits.guideLength(VoiceDocument.normalizedGuide(guide))
    }

    /// `1,234 / 20,000`.
    public var counter: String { Copy.Voices.counter(guideLength) }

    public var isOverCap: Bool { guideLength > VoiceLimits.maxGuideScalars }

    /// The file Save would write.
    public var document: String {
        VoiceDocument.render(name: name, summary: summary, guide: guide)
    }

    /// The parser's verdict on that file.
    public var validation: Result<ParsedVoice, VoiceRejection> {
        VoiceDocument.parse(Data(document.utf8))
    }

    /// What stands between the editor and a save, in the parser's words.
    public var problems: [String] {
        if case let .failure(rejection) = validation { return [Copy.Voices.problem(rejection)] }
        return []
    }

    public var canSave: Bool {
        guard isDirty, case .success = validation else { return false }
        return true
    }

    /// Its voice's file is gone (removed in another app, then Reload): the
    /// editor becomes a new voice holding the same text, unsaved, so a Save
    /// writes it as a new file rather than the user's changes being dropped.
    public func detach() {
        voiceID = nil
        saved = nil
    }

    /// The fields as saved — the voice the store read back — so the editor
    /// is clean again and shows what the parser kept (a trimmed name, a
    /// normalised guide).
    public func didSave(_ voice: Voice) {
        voiceID = voice.id
        name = voice.name
        summary = voice.summary
        guide = voice.guide
        saved = (voice.name, voice.summary, voice.guide)
    }
}
