//  ControlSpaceAskView.swift — the offer to free ⌃Space, on Shortcut & spark
//  and under Settings › General's Shortcut panel (owner, 2026-11-16; DESIGN
//  decision 280).
//
//  Made only while ⌃Space is the shortcut, no press of it has reached Glint
//  and macOS lists ⌃Space as its own — on the step, only after a few seconds
//  with no press (`GeneralState.stepShowsAsk`): where macOS lets ⌃Space
//  through, as macOS 27.2.1 did with the same setting, the press comes first
//  and the offer never does. The owner's words: macOS uses ⌃Space to switch
//  keyboard languages — give it to Glint? With `Open Keyboard Settings` (the
//  existing link, decision 254), the path in words — no documented link goes
//  deeper than the pane — a way to say no, `Keep macOS's shortcut`, and what
//  opens Glint until then: the double tap of ⌃, or, before the Accessibility
//  grant it needs, the menu bar. When macOS's list lets go of ⌃Space it folds
//  to one line, `press it to try it` — only a press says it works.
//
//  Glint changes no system setting: the user unticks macOS's shortcut
//  themselves, in System Settings.

import SwiftUI

struct ControlSpaceAskView: View {
    let state: GeneralState

    var body: some View {
        DesignContextBox { design in
            if let ask = state.controlSpaceAsk {
                ObsidianPanel {
                    VStack(alignment: .leading, spacing: ControlSpaceAskLayout.gap) {
                        status(ask, design: design)
                        if ask == .held {
                            held(design)
                        }
                    }
                    .padding(Tokens.Obsidian.Panel.padding)
                }
                .onChange(of: ask) { _, now in
                    if now == .freed {
                        AccessibilityNotification.Announcement(Copy.General.controlSpaceFreed).post()
                    }
                }
            }
        }
    }

    /// The ask, or its tick: one glyph and one line.
    private func status(_ ask: ControlSpaceAsk, design: DesignContext) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: ControlSpaceAskLayout.glyphGap) {
            Image(systemName: ask == .freed ? "checkmark.circle.fill" : "circle.dashed")
                .font(.system(size: 12))
                .foregroundStyle(ObsidianSurface.ink(ask == .freed ? .selected : .glyph, on: .panel, design: design))
                .accessibilityHidden(true)
            Text(ask == .freed ? Copy.General.controlSpaceFreed : Copy.General.controlSpaceAsk)
                .obsidianType(Tokens.Obsidian.Panel.titleSize, lineHeight: Tokens.Obsidian.Panel.titleLineHeight)
                .foregroundStyle(ObsidianSurface.ink(.row, on: .panel, design: design))
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    /// Where to say yes, the two answers, and what works meanwhile.
    private func held(_ design: DesignContext) -> some View {
        VStack(alignment: .leading, spacing: ControlSpaceAskLayout.gap) {
            detail(Copy.General.controlSpaceAskPath, design: design)
            HStack(alignment: .center, spacing: ControlSpaceAskLayout.buttonGap) {
                Button(Copy.General.openKeyboardSettings) { state.actions?.openKeyboardSettings() }
                    .buttonStyle(ObsidianButtonStyle(.secondary, on: .panel))
                Button(Copy.General.keepMacOSShortcut) { state.actions?.keepMacOSShortcut() }
                    .buttonStyle(ObsidianButtonStyle(.link, on: .panel))
            }
            detail(Copy.General.meanwhile(state.meanwhile), design: design)
        }
        .padding(.leading, ControlSpaceAskLayout.textInset)
    }

    private func detail(_ text: String, design: DesignContext) -> some View {
        Text(text)
            .obsidianType(Tokens.Obsidian.Panel.detailSize, lineHeight: Tokens.Obsidian.Panel.detailLineHeight)
            .foregroundStyle(ObsidianSurface.ink(.detail, on: .panel, design: design))
            .fixedSize(horizontal: false, vertical: true)
    }
}

enum ControlSpaceAskLayout {
    static let gap: CGFloat = 8
    static let glyphGap: CGFloat = 8
    static let buttonGap: CGFloat = 12
    /// The lines under the ask start where its words do: the glyph, 12 pt
    /// wide, and its gap.
    static let textInset: CGFloat = 20
}
