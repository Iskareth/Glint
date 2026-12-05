//  ObsidianScrollColumn.swift — the companion window's one scrolling column
//  (DESIGN §13, decision 240).
//
//  Both shells scroll through this, and `CompanionScrollColumnTests` keeps it the only
//  `ScrollView` under `Views/Companion/`, because the two things it gets right
//  were each found on the owner's screen and neither shows in a render:
//
//    · **A scroller never touches the column.** The scroll view runs wider than
//      the column — to the window's trailing edge, past the shell's gutter — and
//      the column sits at a fixed leading inset in it, so a legacy scroller,
//      macOS's default with an external mouse attached, stands in the gutter and
//      the column stays where it is under either style. A scroll view exactly as
//      wide as its content asked for 15 pt more than its frame and was centred
//      over it, and the mask cut 7.5 pt off the column's leading side.
//    · **The fade says there is more, and only then.** The last
//      `ScrollColumn.fadeLength` of the visible band fades only while content
//      runs on below it, and shrinks with what is left, so it is gone by the
//      scroll's end and never ghosts a sentence with nothing to scroll to
//      (`ScrollColumnFade`).

import SwiftUI

/// What the fade draws, from how much content lies below the visible band.
enum ScrollColumnFade {
    /// As long as what is left to scroll, up to the token: none with nothing
    /// below, so it cannot ghost the last line of a column that fits, and it
    /// shrinks away at the end of a scroll rather than popping off.
    nonisolated static func length(below: CGFloat) -> CGFloat {
        min(max(below, 0), Tokens.Obsidian.ScrollColumn.fadeLength)
    }

    /// Opaque, then gone over the last `length(below:)` points of `height`.
    nonisolated static func mask(height: CGFloat, below: CGFloat) -> LinearGradient {
        let height = max(height, 1)
        let start = max(0, min(1, (height - length(below: below)) / height))
        return LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: start),
                                      .init(color: start < 1 ? .clear : .black, location: 1)],
                              startPoint: .top, endPoint: .bottom)
    }
}

/// `content` in a column `width` wide, `leading` in from the scroll view's edge.
/// The caller gives the scroll view its frame, wider than `leading + width` by at
/// least `ScrollColumn.minimumGutter`.
struct ObsidianScrollColumn<Content: View>: View {
    let width: CGFloat
    let leading: CGFloat
    let height: CGFloat
    /// Under the content, inside the scroll: its margin from the band's foot.
    let bottomInset: CGFloat
    let content: Content

    /// How far the content's end lies below the visible band.
    @State private var below: CGFloat = 0

    private static var space: String { "ObsidianScrollColumn" }

    init(width: CGFloat, leading: CGFloat, height: CGFloat, bottomInset: CGFloat = 0,
         @ViewBuilder content: () -> Content)
    {
        self.width = width
        self.leading = leading
        self.height = height
        self.bottomInset = bottomInset
        self.content = content()
    }

    var body: some View {
        ScrollView {
            content
                .frame(width: width, alignment: .topLeading)
                .padding(.leading, leading)
                .padding(.bottom, bottomInset)
                // Flexible, so the scroll view's own width comes from its frame
                // and never from this content's, whichever scroller it draws.
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .background {
                    GeometryReader { proxy in
                        Color.clear.preference(key: ScrollColumnEndKey.self,
                                               value: proxy.frame(in: .named(Self.space)).maxY)
                    }
                }
        }
        .scrollBounceBehavior(.basedOnSize)
        .coordinateSpace(name: Self.space)
        .frame(height: height)
        .mask(ScrollColumnFade.mask(height: height, below: below))
        .onPreferenceChange(ScrollColumnEndKey.self) { end in
            // `onPreferenceChange`'s closure is `@Sendable` and carries no
            // isolation, so the write hops to the main actor (`ChipRow`).
            Task { @MainActor in below = end - height }
        }
    }
}

/// Where the content ends, in the scroll view's own coordinates.
private struct ScrollColumnEndKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}
