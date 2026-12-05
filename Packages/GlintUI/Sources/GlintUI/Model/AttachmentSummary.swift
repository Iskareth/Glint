//  AttachmentSummary.swift — the screenshot as the popover shows it
//  (PLAN §3.11, DESIGN decisions L1 and L22).
//
//  The capture lane (D) holds the image; the popover shows it twice while it
//  is unsent — a 16 pt thumbnail in the context line, focusable and
//  removable, and a preview row above the capsule so the gap an excluded app
//  leaves is visible before anything is sent (PLAN §3.11 c2, c6). Once sent
//  only the thumbnail stays, and it is no longer a control.
//
//  The image is encoded bytes in memory (`ImageAttachment` [Core]); the
//  `NSImage` the views draw is made from them in the view and never kept
//  anywhere else.

import Foundation
import GlintCore

public struct AttachmentSummary: Sendable, Equatable {
    public let image: ImageAttachment
    /// Sent with a turn: it stays as the thumbnail and is never sent again.
    public var isSent: Bool

    public init(image: ImageAttachment, isSent: Bool) {
        self.image = image
        self.isSent = isSent
    }

    public var pixelWidth: Int { image.pixelWidth }
    public var pixelHeight: Int { image.pixelHeight }
    /// The app the screenshot shows — not necessarily the one Glint was
    /// invoked in (DESIGN decision L3).
    public var appName: String { image.origin.appName }
    public var windowTitle: String? { image.origin.windowTitle }
    /// The encoded bytes the thumbnail and the preview are drawn from.
    public var thumbnailData: Data { image.data }

    /// What VoiceOver says for the thumbnail (DESIGN §10).
    public var accessibilityLabel: String {
        Copy.AXLabel.screenshot(width: pixelWidth, height: pixelHeight, app: appName)
    }
}

extension AttachmentSummary {
    /// Whether a turn carrying `turnImages` sends the screenshots waiting
    /// unsent (`pending`) — true only when every one of them goes with it,
    /// so only then may they be marked sent (`CaptureWiring.didSend`).
    ///
    /// A turn built now reads what waits (`Coordinator.makeTurnInputs`). ⌘R,
    /// `Try again`, the other engine and `Send without screenshot` replay an
    /// earlier turn's inputs instead: that turn's images, never one drawn
    /// since. Marked sent there, a capture the model never received became a
    /// thumbnail with no preview row and no way to send it (the 2026-10-07
    /// review). Compared by identity: two captures of the same pixels are
    /// still two captures.
    public static func turnSendsPending(turnImages: [ImageAttachment], pending: [ImageAttachment]) -> Bool {
        guard !pending.isEmpty else { return false }
        let carried = Set(turnImages.map(\.id))
        return pending.allSatisfy { carried.contains($0.id) }
    }
}
