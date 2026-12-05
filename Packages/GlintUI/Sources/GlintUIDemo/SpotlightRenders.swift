//  SpotlightRenders.swift — lane P2's views as PNGs (M10a; OWNER-CHECKS
//  615–624): the model & effort list, past conversations, the memory notes
//  and the conversation at three text sizes. Settings › Appearance is drawn
//  in its real shell with the other panes (`OnboardingRenders`).
//
//  The glass cannot be drawn off screen, so each sits on a flat stand-in:
//  the Balanced step's even black over a mid grey. Made-up content only.

import AppKit
import GlintCore
import GlintUI
import SwiftUI

@MainActor
enum SpotlightRenders {
    static func write(into directory: URL) {
        let summary = SendSummary(source: .init(words: 142, characters: 812, truncated: false, appName: "Mail",
                                                windowTitle: "Re: Q3 budget"),
                                  memoryIDs: [], screenshots: [], continues: nil, isFollowUp: false)
        let models = [ModelInfo(id: "sonnet", displayName: "Sonnet", isDefault: true),
                      ModelInfo(id: "opus", displayName: "Opus", isDefault: false)]
        var modelEffort = ModelEffortList.list(.init(disclosure: SendDisclosure.of(summary), models: models,
                                                     checkedModel: "sonnet", effort: .low, skills: nil))
        // The Skills section as `VoiceMenu` makes it, drawn by hand: the
        // demo cannot build a skill.
        var rows = modelEffort.rows
        rows.insert(contentsOf: [
            PanelRow(id: "skill:plain", title: "Plain words", isChecked: true, group: Copy.ModelEffort.skillsSection),
            PanelRow(id: "skill:work-email", title: "Work email", group: Copy.ModelEffort.skillsSection),
        ], at: rows.count - 1)
        modelEffort = PanelList(kind: .modelEffort, title: modelEffort.title, rows: rows,
                                focusedIndex: modelEffort.focusedIndex)
        list(modelEffort, scale: .standard, to: directory.appendingPathComponent("spotlight-model-effort.png"))
        list(modelEffort, scale: .largest, to: directory.appendingPathComponent("spotlight-model-effort-160.png"))

        let now = Date()
        let pinned = HistoryRows.Item(id: UUID(), title: "Q3 budget reply", appName: "Mail",
                                      updatedAt: now.addingTimeInterval(-3_600), isPinned: true, status: nil)
        let recent = [HistoryRows.Item(id: UUID(), title: "Trip to Lund", appName: "Notes",
                                       updatedAt: now.addingTimeInterval(-300), isPinned: false, status: nil),
                      HistoryRows.Item(id: UUID(), title: "Release notes", appName: "Slack",
                                       updatedAt: now.addingTimeInterval(-60), isPinned: false, status: .finishing)]
        var past = PastConversationsList.list(pinned: [pinned], recent: recent, now: now)
        list(past, scale: .standard, to: directory.appendingPathComponent("spotlight-past.png"))
        past.requestConfirmation(rowID: pinned.id.uuidString,
                                 text: Copy.PastConversations.unpinConfirmation(pinned.title))
        list(past, scale: .standard, to: directory.appendingPathComponent("spotlight-past-unpin.png"))

        let memories = PanelList(kind: .memories, title: Copy.Lists.memoryHeader(count: 2), rows: [
            PanelRow(id: "a", title: "Anna Berg", detail: "prefers short replies", isChecked: true,
                     isDeletable: true, hint: Copy.Lists.deleteKey),
            PanelRow(id: "b", title: "Q3 budget", detail: "figures due Friday", isChecked: true, isDeletable: true,
                     hint: Copy.Lists.deleteKey),
        ])
        list(memories, scale: .standard, to: directory.appendingPathComponent("spotlight-memory.png"))

        for scale in [TextScale.smallest, .standard, .largest] {
            conversation(scale: scale, to: directory.appendingPathComponent("spotlight-conversation-\(scale.percent).png"))
        }
        shell(into: directory)
    }

    /// Lane P1's shell (OWNER-CHECKS 606–614): the whole popover, from the
    /// bare bar to the card, each state over a stand-in page. Off screen the
    /// glass draws nothing, so the bar shows as the step's even tint over
    /// the page, as a light page would see it at Clear.
    private static func shell(into directory: URL) {
        let cases: [(String, PopoverFixtures.Scenario, (SessionModel) -> Void)] = [
            ("bar", .promptAsk, { _ in }),
            ("bar-beads-out", .prompt, { $0.pointerMoved = true }),
            ("bar-memory", .promptMemory, { _ in }),
            ("bar-screenshot", .promptScreenshot, { _ in }),
            ("bar-no-selection", .noSelection, { _ in }),
            ("bar-act-footer", .actConnectPrompt, { _ in }),
            ("bar-history", .promptHistory, { _ in }),
            ("bar-list", .promptVoiceList, { _ in }),
            ("card-thinking", .streamingThinking, { _ in }),
            ("card-result", .result, { model in
                model.conversationControl = ConversationControlState(title: "Q3", kind: .pin(isPinned: false),
                                                                     accessibilityLabel: "Pin")
            }),
            ("card-error", .errorEmpty, { _ in }),
            ("card-act", .actChatCard, { _ in }),
            ("card-act-sent", .actChatSent, { _ in }),
            ("card-memory", .resultMemoryCard, { _ in }),
            ("notice", .secureInput, { _ in }),
            ("engine-missing", .engineMissing, { _ in }),
        ]
        for (name, scenario, prepare) in cases {
            let model = PopoverFixtures.model(for: scenario)
            prepare(model)
            let height = PopoverLayout.height(of: PopoverLayout.rows(for: model, resultAreaHeight: 60))
            let view = PopoverView(model: model)
                .padding(20)
                .background(Color(white: 0.93))
                .environment(\.colorScheme, .dark)
            host(view, size: CGSize(width: Tokens.Metric.popoverWidth + 40, height: height + 40),
                 to: directory.appendingPathComponent("shell-\(name).png"))
        }
    }

    /// The Balanced step's stand-in: 48 % black over a mid grey.
    private static var glass: Color { Color(white: 0.5 * 0.52) }

    private static func list(_ list: PanelList, scale: TextScale, to url: URL) {
        let height = SpotlightListLayout.height(of: list, scale: scale)
        let view = SpotlightListView(list: list, focus: .listRow(list.focusedIndex), scale: scale, onPick: { _ in })
            .background(glass)
            .environment(\.colorScheme, .dark)
        host(view, size: CGSize(width: SpotlightListLayout.width, height: height), to: url)
    }

    private static func conversation(scale: TextScale, to url: URL) {
        let model = SessionModel()
        model.textScale = scale
        model.beginPrompt(mode: .edit, summary: nil, chips: [], skillNames: [], insertAvailable: true)
        model.beginRecalledConversation([
            RecalledTurn(prompt: "Summarise the thread", answer: "Customers want CSV exports, and three accounts "
                + "would pay more for scheduled ones.", finished: true),
            RecalledTurn(prompt: "Make it shorter for the team channel",
                         answer: "CSV export is this quarter's most-requested feature.", finished: true),
        ], applicable: true)
        let width = Tokens.Metric.contentWidth
        let view = ConversationView(model: model, router: PopoverKeyRouter(model: model), answerHeight: 60,
                                    onAnswerContentHeight: { _ in })
            .frame(width: width, height: 200, alignment: .top)
            .padding(14)
            .background(glass)
            .environment(\.colorScheme, .dark)
        host(view, size: CGSize(width: width + 28, height: 228), to: url)
    }

    private static func host(_ view: some View, size: CGSize, to url: URL) {
        let hosting = NSHostingView(rootView: view)
        hosting.appearance = NSAppearance(named: .darkAqua)
        hosting.frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: hosting.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = hosting
        for _ in 0 ..< 3 {
            RunLoop.main.run(until: Date().addingTimeInterval(0.15))
            hosting.layoutSubtreeIfNeeded()
        }
        guard let bitmap = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { return }
        hosting.cacheDisplay(in: hosting.bounds, to: bitmap)
        guard let png = bitmap.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: url)
    }
}
