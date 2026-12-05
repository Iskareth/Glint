//  ActRenders.swift — act mode's surfaces as PNGs, for the M8 design sign-off
//  (OWNER-CHECKS item 430; DESIGN decisions 190–199).
//
//  The popover's Act scenarios are drawn the way `MemoryRenders` draws its
//  own — an `NSHostingView` at the arithmetic's height, on a flat stand-in for
//  the glass — and Settings › Actions from made-up `ActConnectState`s, in
//  the companion window's 504 pt column, dark as the window always is.
//  Made-up teams, channels and fields only.

import AppKit
import GlintCore
import GlintUI
import SwiftUI

@MainActor
enum ActRenders {
    static func write(into directory: URL) {
        let scenarios: [(PopoverFixtures.Scenario, String)] = [
            (.actWriting, "act-writing"),
            (.actWaiting, "act-waiting"),
            (.actReady, "act-ready"),
            (.actReason, "act-reason"),
            (.actHeld, "act-held"),
            (.actHeldBeside, "act-held-beside"),
            (.actSent, "act-sent"),
            (.actAutoSent, "act-auto-sent"),
            (.actMayHaveHappened, "act-may-have-happened"),
            (.actStopped, "act-stopped"),
            (.actExpired, "act-expired"),
            (.actExpiredBeforeReady, "act-expired-before-ready"),
            (.actWhole, "act-whole"),
            (.actLiteral, "act-literal"),
            (.actEndedBeforeCard, "act-ended-before-card"),
            (.actChatConnecting, "act-chat-connecting"),
            (.actChatWorking, "act-chat-working"),
            (.actChatCard, "act-chat-card"),
            (.actChatCardFound, "act-chat-card-found"),
            (.actChatChanged, "act-chat-changed"),
            (.actChatQuestion, "act-chat-question"),
            (.actChatSent, "act-chat-sent"),
            (.actChatUnread, "act-chat-unread"),
            (.actChatMayHaveHappened, "act-chat-may-have-happened"),
            (.actChatEnded, "act-chat-ended"),
            (.actConnectPrompt, "act-connect-prompt"),
            (.actConnectCard, "act-connect-card"),
            (.actConnectProduct, "act-connect-product"),
            (.actConnectSignIn, "act-connect-sign-in"),
            (.actConnectChecking, "act-connect-checking"),
            (.actChatGPTCard, "act-chatgpt-card"),
            (.actChatGPTWithheldMarkup, "act-chatgpt-withheld-markup"),
            (.actChatGPTWithheldLink, "act-chatgpt-withheld-link"),
            (.actChatGPTWithheldSettle, "act-chatgpt-withheld-settle"),
            (.actChatGPTWithheldSlack, "act-chatgpt-withheld-slack"),
            (.actChatGPTResourceRead, "act-chatgpt-resource-read"),
            (.actOffCard, "act-off-card"),
            (.actOffCardAlone, "act-off-card-alone"),
        ]
        for (scenario, name) in scenarios {
            for (appearance, suffix) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] {
                popover(scenario, appearance: appearance,
                        to: directory.appendingPathComponent("\(name)-\(suffix).png"))
            }
        }
        // The same card as a laptop's screen caps it: it scrolls, the box
        // running past the bottom says there is more (the M8 review's CARD-2),
        // and the reason, the report and the status stay in view (CR-2).
        popover(.actWhole, appearance: .aqua, cap: Tokens.Metric.resultAreaCap(visibleFrameHeight: 900),
                to: directory.appendingPathComponent("act-whole-capped-light.png"))
        popover(.actChatLong, appearance: .aqua, cap: Tokens.Metric.resultAreaCap(visibleFrameHeight: 900),
                to: directory.appendingPathComponent("act-chat-long-capped-light.png"))
        for (name, state) in PopoverFixtures.actConnectStates() {
            pane(state, to: directory.appendingPathComponent("act-settings-\(name).png"))
        }
        for (name, state) in PopoverFixtures.connectionsStates() + PopoverFixtures.chatGPTConnectionsStates() {
            connections(state, to: directory.appendingPathComponent("act-connections-\(name).png"))
        }
    }

    /// Settings › Connections, drawn as `CompanionRenders` draws the companion
    /// window's panes (`ImageRenderer`): a hosting view's cached display left
    /// the pane's rows undrawn.
    private static func connections(_ state: ConnectionsState, to url: URL) {
        let view = ConnectionsPane(state: state)
            .padding(24)
            .frame(width: 560, alignment: .topLeading)
            .background(Color(red: 0x11 / 255, green: 0x11 / 255, blue: 0x14 / 255))
            .environment(\.colorScheme, .dark)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff),
              let png = bitmap.representation(using: .png, properties: [:])
        else {
            FileHandle.standardError.write(Data("could not render \(url.lastPathComponent)\n".utf8))
            return
        }
        try? png.write(to: url)
    }

    private static func popover(_ scenario: PopoverFixtures.Scenario, appearance: NSAppearance.Name,
                                cap: CGFloat = 1_400, to url: URL)
    {
        let model = PopoverFixtures.model(for: scenario)
        model.resultAreaMaxHeight = cap
        let height = PopoverLayout.height(of: PopoverLayout.rows(for: model)) + 40
        let backdrop = appearance == .darkAqua ? Color(white: 0.16) : Color(white: 0.93)
        let view = PopoverView(model: model)
            .background(backdrop)
            .environment(\.colorScheme, appearance == .darkAqua ? .dark : .light)
        let hosting = NSHostingView(rootView: view)
        hosting.appearance = NSAppearance(named: appearance)
        hosting.frame = CGRect(x: 0, y: 0, width: Tokens.Metric.popoverWidth, height: height)
        hosting.layoutSubtreeIfNeeded()
        let window = NSWindow(contentRect: hosting.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = hosting
        for _ in 0 ..< 3 {
            RunLoop.main.run(until: Date().addingTimeInterval(0.15))
            hosting.layoutSubtreeIfNeeded()
            let fitted = hosting.fittingSize
            hosting.frame.size = CGSize(width: Tokens.Metric.popoverWidth, height: max(fitted.height, 60))
            window.setContentSize(hosting.frame.size)
        }
        write(hosting, to: url)
    }

    /// Settings › Actions with one act state, the report empty.
    private static func pane(_ state: ActConnectState, to url: URL) {
        let report = ActionsLoadReport(source: .file, loaded: 6, issues: [], at: Date(timeIntervalSince1970: 1_800_000_000))
        let view = ScrollView {
            ActionsPane(report: report, runtimeIssues: [], revealFailure: nil, act: state, onReveal: {}, onReload: {})
                .padding(24)
        }
        .frame(width: 560, height: 1_500)
        .background(Color(red: 0x11 / 255, green: 0x11 / 255, blue: 0x14 / 255))
        .environment(\.colorScheme, .dark)
        let hosting = NSHostingView(rootView: view)
        hosting.appearance = NSAppearance(named: .darkAqua)
        hosting.frame = CGRect(x: 0, y: 0, width: 560, height: 1_500)
        hosting.layoutSubtreeIfNeeded()
        write(hosting, to: url)
    }

    private static func write(_ view: NSView, to url: URL) {
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            FileHandle.standardError.write(Data("could not render \(url.lastPathComponent)\n".utf8))
            return
        }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        guard let png = bitmap.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: url)
    }
}
