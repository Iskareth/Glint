//  AttachmentViews.swift — the screenshot in the popover: a thumbnail in the
//  context line and, while it is unsent, a preview above the capsule
//  (PLAN §3.11 c2 and c6, DESIGN decision L1).
//
//  Both draw the encoded bytes `ImageAttachment` [Core] holds in memory. The
//  `NSImage` is made here, in the view, from those bytes, and is never kept or
//  written anywhere: a screenshot is "held in memory only … never written to
//  disk, not even as a temporary file" (CLAUDE.md).

import AppKit
import SwiftUI

/// The image of an attachment, decoded from its bytes for drawing.
private func image(of attachment: AttachmentSummary) -> NSImage? {
    NSImage(data: attachment.thumbnailData)
}

/// 16 pt high, at most 40 pt wide, radius 3 (DESIGN §6.5). Focusable and
/// removable while the screenshot is unsent — ⌫ removes it, and VoiceOver
/// offers `Remove` — and inert once it has been sent.
struct AttachmentThumbnail: View {
    let attachment: AttachmentSummary
    let isFocused: Bool
    let onFocus: () -> Void
    let onRemove: () -> Void

    private var width: CGFloat {
        PopoverLayout.thumbnailWidth(pixelWidth: attachment.pixelWidth, pixelHeight: attachment.pixelHeight)
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Tokens.Shape.thumbnailRadius, style: .continuous)
        let picture = Group {
            if let image = image(of: attachment) {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                Tokens.Palette.chipBackground
            }
        }
        .frame(width: width, height: Tokens.Metric.thumbnailHeight)
        .clipShape(shape)
        .overlay { shape.strokeBorder(Tokens.Palette.hairline, lineWidth: 1) }

        if attachment.isSent {
            picture
                .accessibilityElement()
                .accessibilityLabel(attachment.accessibilityLabel)
                .accessibilityAddTraits(.isImage)
        } else {
            Button(action: onFocus) { picture }
                .buttonStyle(.plain)
                .focusRing(shape, isFocused: isFocused)
                .accessibilityLabel(attachment.accessibilityLabel)
                .accessibilityAddTraits(.isImage)
                .accessibilityAction(named: Copy.AXLabel.removeScreenshot, onRemove)
        }
    }
}

/// The unsent screenshot as it will be sent, aspect-fit to the content width
/// and at most 96 pt high, directly above the capsule it will be sent with. No
/// controls: the gap an excluded app leaves is visible here before anything is
/// sent (PLAN §3.11 c6).
struct AttachmentPreviewRow: View {
    let attachment: AttachmentSummary
    /// Tab reached it (`FocusTarget.attachment`): ⌫ removes it (T18).
    var isFocused = false
    var onFocus: () -> Void = {}
    var onRemove: () -> Void = {}

    private var height: CGFloat {
        PopoverLayout.previewHeight(pixelWidth: attachment.pixelWidth, pixelHeight: attachment.pixelHeight)
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Tokens.Shape.previewRadius, style: .continuous)
        HStack(spacing: 0) {
            // M10a: with no context line the preview is the screenshot's one
            // element — a click puts the keyboard on it, ⌫ removes it, and
            // VoiceOver can remove it too.
            Button(action: onFocus) {
                Group {
                    if let image = image(of: attachment) {
                        Image(nsImage: image)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                    } else {
                        Tokens.Palette.glassSecondaryInk.opacity(0.2)
                    }
                }
                .clipShape(shape)
                .overlay { shape.strokeBorder(Tokens.Palette.glassSecondaryInk.opacity(0.35), lineWidth: 1) }
                .focusRing(shape, isFocused: isFocused)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(attachment.accessibilityLabel)
            .accessibilityAddTraits(.isImage)
            .accessibilityAction(named: Copy.AXLabel.removeScreenshot, onRemove)
            Spacer(minLength: 0)
        }
        .frame(height: height)
    }
}
