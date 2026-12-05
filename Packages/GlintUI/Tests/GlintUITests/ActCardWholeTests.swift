//  ActCardWholeTests.swift — the Review card shows every word it sends (the
//  M8 review's CARD-2 and CARD-3; DESIGN decision 192; THREAT-MODEL T20).
//
//  What is sent is what the card shows only if the card shows all of it:
//  a model-filled field's editor grows with its text — the card scrolls, the
//  field never hides lines below a fixed height — a frozen literal is drawn
//  whole on as many lines as it takes, and what sanitising did, the CLI's
//  reason, `Not set:` and the status wrap whole. Each is held here by the
//  arithmetic that places the panel and by AppKit's own layout of the text.

import AppKit
import Foundation
@testable import GlintCore
import SwiftUI
import Testing
@testable import GlintUI

@MainActor
@Suite("Act mode: the card shows every word")
struct ActCardWholeTests {
    static let font = Tokens.Typography.AppKitFont.result
    static var lineHeight: CGFloat { NSLayoutManager().defaultLineHeight(for: font) }

    /// The review's probe: a 14-line description, and a long wrapping one.
    static let fourteenLines = (1 ... 14).map { "Line \($0) of what the values turn wrote." }.joined(separator: "\n")
    static let paragraph = String(repeating: "A sentence the values turn wrote about the spend. ", count: 40)

    /// The height AppKit lays `text` out at in the editor's text view —
    /// configured as `ActFieldEditor` configures it — the extra line after a
    /// final line break included.
    static func editorTextHeight(_ text: String) -> CGFloat {
        let width = Tokens.Metric.contentWidth - 2 * PopoverLayout.actEditorInset
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: width, height: 10))
        textView.font = font
        textView.textContainerInset = .zero
        textView.textContainer?.lineFragmentPadding = 0
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.string = text
        guard let layout = textView.layoutManager, let container = textView.textContainer else { return .infinity }
        layout.ensureLayout(for: container)
        return max(layout.usedRect(for: container).maxY, layout.extraLineFragmentRect.maxY)
    }

    static func card(description: String) -> ActCardModel {
        var card = ActCardModelTests.card()
        card.fields[1].text = description
        return card
    }

    /// CARD-2: each editor is as tall as its text — whatever the values turn
    /// wrote, or the user typed — and never shorter than its two or five
    /// lines; nothing hides below it.
    @Test func eachEditorIsAsTallAsItsText() throws {
        for text in [Self.fourteenLines, Self.paragraph, Self.fourteenLines + "\n", "", "One line."] {
            let card = Self.card(description: text)
            guard let line = card.lines.first(where: { if case .field(1, _, _, _) = $0 { true } else { false } })
            else {
                Issue.record("no Description editor")
                continue
            }
            let counted = PopoverLayout.actCardLineHeight(line)
            let editor = counted - PopoverLayout.actFieldLabelHeight - PopoverLayout.actFieldGap
                - 2 * PopoverLayout.actEditorInset
            #expect(editor + 0.5 >= Self.editorTextHeight(text), "\(text.prefix(20))…: \(editor)")
            #expect(editor + 0.5 >= 5 * Self.lineHeight, "a body is never shorter than five lines")
        }
        // A title keeps its two lines, and grows past them too.
        var title = ActCardModelTests.card()
        title.fields[0].text = Self.paragraph
        guard let line = title.lines.first(where: { if case .field(0, _, _, _) = $0 { true } else { false } }) else {
            Issue.record("no Title editor")
            return
        }
        let editor = PopoverLayout.actCardLineHeight(line) - PopoverLayout.actFieldLabelHeight
            - PopoverLayout.actFieldGap - 2 * PopoverLayout.actEditorInset
        #expect(editor + 0.5 >= Self.editorTextHeight(Self.paragraph))
    }

    /// The editor as drawn — the real `ActFieldEditor` in its counted frame
    /// — lays every line of its text out inside what its box shows.
    @Test func theDrawnEditorShowsEveryLine() throws {
        let session = SessionModel()
        session.state = .act
        session.actCard = Self.card(description: Self.fourteenLines)
        let lines = try #require(session.actCard?.lines)
        let field = try #require(lines.first { if case .field(1, _, _, _) = $0 { true } else { false } })
        let height = PopoverLayout.actCardLineHeight(field)
        let host = NSHostingView(rootView: ActCardRow(model: session, line: field, router: PopoverKeyRouter(model: session))
            .frame(width: Tokens.Metric.contentWidth, height: height, alignment: .top))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: Tokens.Metric.contentWidth, height: height),
                              styleMask: [.borderless], backing: .buffered, defer: true)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        let scroll = try #require(Self.first(NSScrollView.self, in: host), "the editor was not drawn")
        let text = try #require(scroll.documentView as? NSTextView)
        #expect(text.string == Self.fourteenLines)
        let layout = try #require(text.layoutManager)
        let container = try #require(text.textContainer)
        layout.ensureLayout(for: container)
        #expect(layout.usedRect(for: container).maxY <= scroll.contentView.bounds.height + 0.5,
                "\(layout.usedRect(for: container).maxY) laid out in \(scroll.contentView.bounds.height)")
        window.contentView = nil
    }

    /// CARD-3: a frozen literal is sent as the user, so it is drawn whole —
    /// the review's probe, a learned `create_comment` whose `body` is a
    /// 3,000-scalar literal with five line breaks.
    @Test func aMultiLineFrozenLiteralIsDrawnWhole() throws {
        let body = "Looks fine.\n\n\n\n\n" + String(repeating: "A paragraph posted as you. ", count: 110)
        let line = ActCardLine.frozen(name: "body", value: body)
        let width = Tokens.Metric.contentWidth
        let needed = PopoverLayout.textLines("body  " + body, width: width, maxLines: 10_000)
        #expect(needed > 40)
        let counted = PopoverLayout.actCardLineHeight(line)
        #expect(counted >= CGFloat(needed) * Self.lineHeight, "\(counted) for \(needed) lines")
        let session = SessionModel()
        let rendered = NSHostingView(rootView: ActCardRow(model: session, line: line, router: PopoverKeyRouter(model: session))
            .frame(width: width)).fittingSize.height
        #expect(rendered >= CGFloat(needed) * Self.lineHeight - 1, "drawn \(rendered) for \(needed) lines")
        #expect(rendered <= counted + 1)
        // A one-line literal keeps its one row.
        #expect(PopoverLayout.actCardLineHeight(.frozen(name: "Team", value: "ENG")) == Tokens.Metric.panelListRowHeight)
    }

    /// What sanitising did, the CLI's reason, `Not set:` and the status are
    /// counted and drawn whole: six kept links are six links on the card.
    @Test func theCardsSentencesWrapWhole() throws {
        let links = (1 ... 6).map { ActSanitiserReport.KeptLink(target: "https://example.com/a/long/path/\($0)", text: nil) }
        var card = ActCardModelTests.card()
        card.report = ActSanitiserReport(keptURLs: links)
        card.apply(.ready(.showCard(reason: String(repeating: "Your organisation asks before this tool runs. ", count: 8))))
        card.fields += (1 ... 12).map {
            ActCardModel.Field(path: ActFieldPath(key: "absent_field_number_\($0)"), name: "absent_field_number_\($0)",
                               fieldClass: .absent, kind: .string, text: nil)
        }
        let session = SessionModel()
        // A status naming a 60-character label, and the auto line.
        let label = String(String(repeating: "Engineering triage ", count: 4).prefix(60))
        let longStatus = ActCardLine.status(Copy.Act.mayHaveHappened(.withdrawn, label: label))
        // The managed residue, the longest of the residue sentences, and a
        // learned tool's reach, which names its vendor.
        var managed = ActCardModelTests.card()
        managed.apply(.ready(.managedPolicy(reason: nil)))
        managed.reach = Copy.Act.reach(nil, serverName: "claude.ai " + String(repeating: "Vendor", count: 8))
        for line in card.lines + managed.lines + [longStatus, .detail(Copy.Act.sentWithoutReview)] {
            let text: String
            let width: CGFloat
            switch line {
            case let .status(sentence):
                (text, width) = (sentence, PopoverLayout.errorSentenceWidth(symbolName: PopoverLayout.actNoteSymbol))
            case let .detail(sentence) where sentence == Copy.Act.sentWithoutReview:
                (text, width) = (sentence, Tokens.Metric.contentWidth)
            case let .note(sentence, _):
                (text, width) = (sentence, PopoverLayout.errorSentenceWidth(symbolName: PopoverLayout.actNoteSymbol))
            case let .warning(sentence, _):
                (text, width) = (sentence, PopoverLayout.errorSentenceWidth(symbolName: PopoverLayout.actWarningSymbol))
            case let .detail(sentence) where sentence.hasPrefix("Not set:"):
                (text, width) = (sentence, Tokens.Metric.contentWidth)
            default: continue
            }
            let needed = PopoverLayout.textLines(text, width: width, maxLines: 10_000)
            let counted = PopoverLayout.actCardLineHeight(line)
            #expect(counted >= CGFloat(needed) * Self.lineHeight, "\(text.prefix(30))…: \(counted) for \(needed)")
            let rendered = NSHostingView(rootView: ActCardRow(model: session, line: line,
                                                              router: PopoverKeyRouter(model: session))
                    .frame(width: Tokens.Metric.contentWidth)).fittingSize.height
            #expect(rendered <= counted + 1, "\(text.prefix(30))…: drawn \(rendered) in \(counted)")
            #expect(rendered >= CGFloat(needed) * Self.lineHeight - 1, "\(text.prefix(30))…: drawn \(rendered)")
        }
    }

    /// The verb names a learned tool's own name, up to 64 characters, and its
    /// vendor, and ends "as you": all of it is what the card says it will do,
    /// so it wraps whole too, counted in the weight it is drawn in.
    @Test func aLearnedToolsVerbIsDrawnWhole() throws {
        let long = "mcp__claude_ai_Linear__create_comment_on_every_issue_in_the_team_project_and_cycle_now"
        let verb = Copy.Act.verb(table: nil, serverName: "claude.ai Linear", toolName: long)
        #expect(verb.hasSuffix(" as you"))
        let line = ActCardLine.heading(verb)
        let width = Tokens.Metric.contentWidth
        let session = SessionModel()
        let rendered = NSHostingView(rootView: ActCardRow(model: session, line: line, router: PopoverKeyRouter(model: session))
            .frame(width: width)).fittingSize.height
        let counted = PopoverLayout.actCardLineHeight(line)
        #expect(rendered > Tokens.Metric.panelListRowHeight, "cut at one line: \(rendered)")
        #expect(rendered <= counted + 1, "drawn \(rendered) in \(counted)")
        // A known table's verb keeps its one row.
        #expect(PopoverLayout.actCardLineHeight(.heading("Create a Linear issue as you")) == Tokens.Metric.panelListRowHeight)
    }

    /// Past the result area's cap the card scrolls: nothing is cut, and the
    /// scroller shows once as the card appears, since an overlay scroller is
    /// otherwise hidden until it is used. The flash is AppKit's to draw, so
    /// the source holds it (CLAUDE.md pattern 2). What stays in view is
    /// `ActCardInViewTests`.
    @Test func aCardPastItsCapScrollsAndSaysSo() throws {
        let session = ActPopoverTests.acting()
        session.showActCard(Self.card(description: Self.fourteenLines))
        session.resultAreaMaxHeight = 200
        let lines = try #require(session.actCardLines)
        let height = PopoverLayout.actCardHeight(lines)
        #expect(height > 200)
        #expect(PopoverLayout.rows(for: session).actCardHeight == 200)
        let view = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/GlintUI/Views/ActCardView.swift")
        let source = codeLines(of: try String(contentsOf: view, encoding: .utf8))
        #expect(source.contains { $0.contains(".scrollDisabled(height <= shown)") })
        #expect(source.contains { $0.contains(".scrollIndicatorsFlash(onAppear: true)") })
    }

    static func first<View: NSView>(_ type: View.Type, in view: NSView) -> View? {
        if let match = view as? View { return match }
        for subview in view.subviews {
            if let match = first(type, in: subview) { return match }
        }
        return nil
    }
}
