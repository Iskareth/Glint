//  CaptureFlow.swift — the screenshot's state, and what each moment of a
//  capture means, as one value (PLAN §3.11; DESIGN §4.1, decisions 63, 69,
//  75; M5 lane D).
//
//  App has no tests (CLAUDE.md pattern 2), so the rules live here and
//  `CaptureWiring` [App] only runs them:
//
//  - **The attachment**: one screenshot, unsent or sent. Only an unsent one
//    is pending — what the next turn carries. A turn that carries it marks it
//    sent (`didSend`): it stays as the thumbnail and is never pending again.
//    It can be removed only while unsent. A second capture replaces the
//    first — the engines take one a turn (`ImageInputGuard.maxImagesPerTurn`).
//  - **Where a capture may start**: the capture button from Prompt, Result or
//    Error; the optional capture shortcut from idle or the spark (the
//    capture-first path, DESIGN decision L10 of the M5 plan) — and, with the
//    popover open, as the button. Neither while the model the turn would go
//    to cannot read images.
//  - **How it ends**: a capture is a ticket, and only the ticket in flight can
//    finish. The invocation shortcut pressed while capturing cancels it at
//    once (`cancel`); whatever the overlay or the system says after that is
//    for a ticket that is gone, and is dropped. From the popover every
//    outcome shows the popover again — a failure with the capture-failed row
//    (decision 69); from the shortcut a drawn capture opens Ask, and a
//    cancelled one ends quietly.
//
//  After a turn the model refused for its screenshot (`.imagesUnsupported`)
//  the screenshot **stays sent** (DESIGN decision 103): made pending again
//  it would take ⏎ from the error row's `Send without screenshot` and send
//  the same image to the same model (decision 75), and ⌘R — the way to send
//  it after choosing a model that reads images — would no longer be claimed.

import Foundation
import GlintCore

public struct CaptureFlow: Sendable, Equatable {
    /// How a capture was asked for.
    public enum Entry: Sendable, Equatable {
        /// The capsule's capture button: from the popover, back to it.
        case button
        /// The optional capture shortcut from idle or the spark: a drawn
        /// capture opens Ask with it, and no text is read.
        case shortcut
    }

    /// What Glint is doing when a capture is asked for — App's phase, as this
    /// module can name it.
    public enum Context: Sendable, Equatable {
        case idle
        case spark
        /// A popover is open, in this state.
        case panel(PopoverState)
        /// Opening, a notice, applying, or a capture already running.
        case busy
    }

    /// One capture. Only the one in flight can finish.
    public struct Ticket: Sendable, Equatable {
        let id: Int
        public let entry: Entry
    }

    /// What a capture came to.
    public enum Outcome: Sendable, Equatable {
        case captured(ImageAttachment)
        /// Esc, a right-click, a click instead of a drag, a Space or display
        /// change.
        case cancelled
        /// The permission went, the system failed or timed out, another
        /// capture was still in flight, or nothing could be encoded.
        case failed
    }

    /// What App does once a capture ends.
    public enum Ending: Sendable, Equatable {
        /// Show the popover again where it was; `failed` adds the
        /// capture-failed row. A captured screenshot is already attached.
        case reshow(failed: Bool)
        /// The capture-first path drew one: open Ask, the screenshot attached
        /// — or, when it failed, with the capture-failed row and none.
        case openAsk(failed: Bool)
        /// The capture-first path was cancelled: nothing to show.
        case endQuietly
    }

    /// The screenshot, sent or not.
    public private(set) var attachment: AttachmentSummary?
    /// The capture in flight.
    public private(set) var inFlight: Ticket?
    private var nextID = 0

    public init() {}

    /// The screenshots the next turn carries: the attachment while unsent.
    public var pendingImages: [ImageAttachment] {
        guard let attachment, !attachment.isSent else { return [] }
        return [attachment.image]
    }

    public var isCapturing: Bool { inFlight != nil }

    // MARK: Starting

    /// The capture that `entry` starts in `context`, or nil when none may:
    /// the button only from Prompt, Result or Error; the shortcut from idle or
    /// the spark, and in those three states as the button; never while
    /// another capture, a read, a notice or an insertion is running — and
    /// never when the model the turn would go to cannot read images
    /// (`acceptsImages`): the button is hidden then (§16.1.6), and a
    /// screenshot could only end in `.imagesUnsupported`.
    public static func entry(for entry: Entry, in context: Context, acceptsImages: Bool) -> Entry? {
        guard acceptsImages else { return nil }
        switch context {
        case let .panel(state):
            switch state {
            case .prompt, .result, .error: return .button
            // An act carries no screenshot (M8 §0 step 1).
            case .streaming, .engineMissing, .notice, .act: return nil
            }
        case .idle, .spark:
            return entry == .shortcut ? .shortcut : nil
        case .busy:
            return nil
        }
    }

    /// Starts a capture: its ticket, or nil when none may start.
    public mutating func begin(_ entry: Entry, in context: Context, acceptsImages: Bool) -> Ticket? {
        guard inFlight == nil,
              let resolved = Self.entry(for: entry, in: context, acceptsImages: acceptsImages)
        else { return nil }
        nextID += 1
        let ticket = Ticket(id: nextID, entry: resolved)
        inFlight = ticket
        return ticket
    }

    // MARK: Ending

    /// The capture in flight is over, with `outcome`. Nil when `ticket` is no
    /// longer the one in flight — cancelled meanwhile — and its outcome is
    /// dropped.
    public mutating func finish(_ ticket: Ticket, with outcome: Outcome) -> Ending? {
        guard inFlight == ticket else { return nil }
        inFlight = nil
        if case let .captured(image) = outcome {
            // A second capture replaces the first, sent or not.
            attachment = AttachmentSummary(image: image, isSent: false)
        }
        let failed = outcome == .failed
        switch ticket.entry {
        case .button:
            return .reshow(failed: failed)
        case .shortcut:
            return outcome == .cancelled ? .endQuietly : .openAsk(failed: failed)
        }
    }

    /// The invocation shortcut pressed while a capture runs: it ends now, as
    /// cancelled, and whatever arrives for it later is dropped.
    public mutating func cancel() -> Ending? {
        guard let ticket = inFlight else { return nil }
        return finish(ticket, with: .cancelled)
    }

    // MARK: The attachment

    /// The pending screenshot went with a turn: it stays as the thumbnail and
    /// is never pending again.
    public mutating func didSend() {
        guard var sent = attachment, !sent.isSent else { return }
        sent.isSent = true
        attachment = sent
    }

    /// ⌫ on the thumbnail. Only an unsent screenshot can be removed; a sent
    /// one is part of the conversation on screen.
    @discardableResult
    public mutating func remove() -> Bool {
        guard let attachment, !attachment.isSent else { return false }
        self.attachment = nil
        return true
    }

    /// The popover session ended: the screenshot goes with it, and a capture
    /// still running finishes into nothing.
    public mutating func sessionEnded() {
        attachment = nil
        inFlight = nil
    }

    /// Whether the popover's copy of an ended session's screenshot may be
    /// let go in `context`: only while nothing shows the session model —
    /// idle, or the spark. A popover, a notice, an opening, an insertion or
    /// a capture each belong to a session that has set, or is setting, its
    /// own; clearing it there could hide a screenshot the next turn sends.
    /// How long after a session ends its screenshot's last copy — the
    /// popover's — is let go, if `mayReleaseShownScreenshot` then allows it:
    /// the popover's fade-out (`motion.fade`) and 100 ms more, so the fading
    /// panel keeps its preview row and its `Screenshot of …` to the end,
    /// and up to 3.5 MB is not kept for nothing after (`CaptureWiring
    /// .sessionEnded` [App] waits this long).
    public static var shownScreenshotReleaseDelay: Duration {
        .milliseconds(Int((Tokens.Motion.fadeDuration * 1_000).rounded(.up)) + 100)
    }

    public static func mayReleaseShownScreenshot(in context: Context) -> Bool {
        switch context {
        case .idle, .spark: true
        case .panel, .busy: false
        }
    }

    /// The notice row after a capture from the popover: the capture-failed row
    /// after a failure; after anything else, the row it found — except a
    /// capture-failed row from an earlier attempt, which a later one answers.
    public static func notice(after failed: Bool, current: NoticeKind?) -> NoticeKind? {
        if failed { return .captureFailed }
        return current == .captureFailed ? nil : current
    }
}
