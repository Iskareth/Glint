//  MarkDetail.swift — how much of the mark a surface draws.

/// How much of the mark a surface draws, smallest first.
public enum MarkDetail: Sendable, CaseIterable {
    /// The silhouette in one ink, nothing else: a template image the system
    /// tints (the menu bar).
    case silhouette
    /// The silhouette in one fill — white on the spark's glass and in the
    /// capsule (M10a: strictly monochrome) — with no light and no glow.
    case flat
    /// The lit treatment (`LitMark`): the orbit lit from the far side to the
    /// near side, the white star and its glow, on black — the app icon at
    /// every size and the Welcome badge.
    case lit
}
