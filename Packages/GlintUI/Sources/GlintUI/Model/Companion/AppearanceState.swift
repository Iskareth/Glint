//  AppearanceState.swift — Settings › Appearance (M10a lane P2; DESIGN
//  decisions 306, 307, 328).
//
//  Two choices, each kept at once (`PreferenceStore.setGlassClearness`,
//  `setTextScale` [Core]): the glass's clearness — Clear (the default),
//  Balanced, Frosted — and Glint's own text size, 80 % to 160 % on the
//  ladder `TextScale` keeps, the same steps ⌘− / ⌘+ / ⌘0 take in the
//  popover. The pane writes through `AppearanceActions`, which App's General
//  section implements; the popover reads the preferences when it opens.

import Foundation
import GlintCore
import Observation

/// What the pane's choices reach: App keeps each one.
@MainActor
public protocol AppearanceActions: AnyObject {
    func setGlassClearness(_ clearness: GlassClearness)
    func setTextScale(_ scale: TextScale)
}

@MainActor
@Observable
public final class AppearanceState {
    public private(set) var clearness: GlassClearness
    public private(set) var textScale: TextScale
    @ObservationIgnored public weak var actions: (any AppearanceActions)?

    public init(clearness: GlassClearness = .default, textScale: TextScale = .standard) {
        self.clearness = clearness
        self.textScale = textScale
    }

    /// The preferences as they are now (the pane is shown, or a popover's
    /// ⌘+ changed the size while it was open).
    public func load(clearness: GlassClearness, textScale: TextScale) {
        self.clearness = clearness
        self.textScale = textScale
    }

    /// A clearness step chosen: kept, unless it is the one already kept.
    public func choose(_ clearness: GlassClearness) {
        guard clearness != self.clearness else { return }
        self.clearness = clearness
        actions?.setGlassClearness(clearness)
    }

    /// `A−`, `A+` or the default: one step of the ladder, kept. Returns
    /// whether the size changed — at an end the button is drawn disabled.
    @discardableResult
    public func change(_ change: TextScaleChange) -> Bool {
        let next: TextScale = switch change {
        case .larger: textScale.larger
        case .smaller: textScale.smaller
        case .standard: .standard
        }
        guard next != textScale else { return false }
        textScale = next
        actions?.setTextScale(next)
        return true
    }

    public var canShrink: Bool { !textScale.isSmallest }
    public var canGrow: Bool { !textScale.isLargest }
}
