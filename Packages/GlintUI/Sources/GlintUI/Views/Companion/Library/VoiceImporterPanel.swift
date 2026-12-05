//  VoiceImporterPanel.swift — the importer, as a flow in the list's place
//  (M6a, D27; DESIGN §9.5; THREAT-MODEL T15).
//
//  First the skills a scan found — text-only skills first, each with its
//  markers (`VoiceMenu`) — then, in their place, one skill's whole `SKILL.md`
//  as inert plain text (`InertTextView`, a fixed 200 pt that scrolls inside
//  itself) with `Import`, which stays disabled until that preview has been on
//  screen (`VoiceImportState.previewedID`, `VoiceRules.importable`). What it
//  imports is the bytes the preview showed. A skill outside the skill folders
//  is listed by its folder's name and read only when the user asks. The scan
//  runs when the importer opens and on `Rescan` — nothing watches the
//  folders.

import GlintCore
import SwiftUI

struct VoiceImporterPanel: View {
    let state: LibraryState
    let importer: VoiceImportState
    let actions: any VoicePaneActions
    let place: LibraryPlace

    var body: some View {
        Group {
            if let candidate = importer.selected {
                preview(candidate)
            } else {
                skills
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    // MARK: - The skills found

    private var skills: some View {
        VStack(alignment: .leading, spacing: LibraryLayout.blockSpacing) {
            if !place.isCompact {
                LibraryBackLink(title: Copy.Library.backToVoices) { state.back()?.run(on: actions) }
            }
            LibraryParagraph(text: Copy.Voices.importIntro)
            ObsidianSection(title: Copy.Voices.importTitle) {
                ObsidianPanel {
                    if importer.isScanning {
                        // A readout, still: nothing in the companion spins
                        // (DESIGN §7).
                        StatusReadout(.checking, text: Copy.Voices.scanning, on: .panel)
                            .padding(.horizontal, Tokens.Obsidian.Panel.padding)
                            .frame(maxWidth: .infinity, minHeight: Tokens.Obsidian.Panel.rowMinHeight,
                                   alignment: .leading)
                    } else if importer.candidates.isEmpty {
                        ObsidianRow(title: Copy.Voices.noSkills)
                    } else {
                        ForEach(Array(importer.candidates.enumerated()), id: \.element.id) { index, candidate in
                            row(candidate, separatorAbove: index > 0)
                        }
                    }
                }
            }
            VStack(alignment: .leading, spacing: LibraryLayout.lineSpacing) {
                if !importer.isScanning, !importer.candidates.isEmpty {
                    LibraryQuietLine(text: Copy.Voices.choosePreview)
                }
                ForEach(importer.skippedRoots, id: \.self) { root in
                    LibraryQuietLine(text: Copy.Voices.skippedRoot(root))
                }
                LibraryQuietLine(text: Copy.Voices.syncedHelp)
            }
            if let message = importer.message {
                CompanionNoticeRow(glyph: "exclamationmark.triangle", sentence: message)
            }
            Button(Copy.Voices.rescan) { actions.rescan() }
                .buttonStyle(ObsidianButtonStyle(.secondary, on: .base))
                .disabled(importer.isScanning)
        }
    }

    /// One skill: its name and its markers — what a rescan says of it first —
    /// and the whole row opens its preview.
    private func row(_ candidate: SkillCandidate, separatorAbove: Bool) -> some View {
        let markers = VoiceMenu.markers(candidate, upstream: importer.upstream(of: candidate.id))
        return Button { importer.choose(candidate.id) } label: {
            ObsidianRow(title: candidate.displayName,
                        detail: markers.isEmpty ? nil : markers.joined(separator: Copy.separator),
                        separatorAbove: separatorAbove) {
                LibraryRowChevron()
            }
        }
        .buttonStyle(LibraryRowButtonStyle())
        .accessibilityLabel(Copy.Library.readSkill(candidate.displayName))
    }

    // MARK: - One skill's preview

    private func preview(_ candidate: SkillCandidate) -> some View {
        let upstream = importer.upstream(of: candidate.id)
        let markers = VoiceMenu.markers(candidate, upstream: upstream)
        return VStack(alignment: .leading, spacing: LibraryLayout.blockSpacing) {
            LibraryBackLink(title: Copy.Library.backToSkills) { state.backToSkills() }
            ObsidianPanel {
                ObsidianRow(title: candidate.displayName,
                            detail: markers.isEmpty ? nil : markers.joined(separator: Copy.separator))
            }
            switch candidate.state {
            case let .inside(file):
                VStack(alignment: .leading, spacing: LibraryLayout.lineSpacing) {
                    LibraryQuietLine(text: heading(upstream))
                    if let added = file.addedName {
                        LibraryQuietLine(text: Copy.Skills.addedName(added))
                    }
                    LibraryTextWell(height: LibraryLayout.previewHeight) {
                        InertTextView(text: String(decoding: file.bytes, as: UTF8.self))
                            .id(candidate.id)
                            .onAppear { importer.previewedID = candidate.id }
                    }
                }
            case .outside:
                VStack(alignment: .leading, spacing: LibraryLayout.lineSpacing) {
                    LibraryParagraph(text: Copy.Voices.outsidePreview)
                    Button(Copy.Voices.readOutside) { actions.readOutside(candidate.id) }
                        .buttonStyle(ObsidianButtonStyle(.secondary, on: .base))
                }
            case let .unreadable(reason):
                LibraryParagraph(text: Copy.Voices.unreadableSkill(reason))
            }
            if let message = importer.message {
                CompanionNoticeRow(glyph: "exclamationmark.triangle", sentence: message)
            }
            HStack(spacing: LibraryLayout.buttonGap) {
                Spacer(minLength: 0)
                switch upstream {
                case .new:
                    Button(Copy.Voices.importConfirm) { actions.importSelected(in: place) }
                        .buttonStyle(ObsidianButtonStyle(.primary, on: .base, returnGlyph: false))
                        .disabled(importer.importable == nil)
                case .imported:
                    // Shown once: never offered for a second copy.
                    StatusReadout(.detected, text: Copy.Skills.imported)
                case .changed:
                    // Never followed: the new bytes go over Glint's copy only
                    // on this press, once they have been on screen.
                    Button(Copy.Skills.update) { actions.updateSelected() }
                        .buttonStyle(ObsidianButtonStyle(.primary, on: .base, returnGlyph: false))
                        .disabled(importer.updatable == nil)
                }
            }
        }
    }

    /// What the preview's quiet line says, by what the scan says of it.
    private func heading(_ upstream: SkillUpstream) -> String {
        switch upstream {
        case .new: Copy.Voices.previewHeading
        case .imported: Copy.Skills.alreadyImported
        case .changed: Copy.Skills.updateHeading
        }
    }
}
