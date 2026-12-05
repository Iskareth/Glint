//  NoticeLifecycle.swift — when a notice surface goes.
//
//  DESIGN §3 and §9.4 as a value. `Coordinator` [App] owns the timer and the
//  window and does what `handle(_:)` returns; every rule about *when* lives
//  here, where it is tested, because App has no test target and a rule that
//  lives only in its caller is untested however right it looks (CLAUDE.md,
//  "a correct, tested helper that no caller calls").

import Foundation

/// The lifetime of one notice surface: shown, held while a notice that explains
/// itself is under the pointer, and gone after `motion.noticeAutoDismiss` — or
/// at once when the user acts anywhere else.
///
/// **Why "anywhere else" ends it, hovered or not.** The first version held a
/// hovered notice with nothing else able to end it, and the pointer is usually
/// already on the paste notice when it appears: it is placed just below the
/// selection, where the user's pointer rests after clicking the spark. So it
/// stayed indefinitely — over the next app after ⌘-Tab, and still saying
/// "Pasted" after ⌘Z had undone the paste. DESIGN §3 forbids staying on screen
/// after attention moves away; a key or a click in another app is exactly that.
public struct NoticeLifecycle: Sendable, Equatable {
    public enum Event: Sendable, Equatable {
        case shown(NoticeKind)
        case hoverBegan
        case hoverEnded
        /// A key released or a mouse button pressed in another application.
        /// Glint's global monitors see only other apps' events, so this can
        /// never be a click on the notice itself.
        case activityElsewhere
        case timerFired
    }

    public enum Action: Sendable, Equatable {
        case startTimer
        case cancelTimer
        case dismiss
        case nothing
    }

    public private(set) var kind: NoticeKind?
    private var hovered = false

    public init() {}

    /// Whether a notice is showing, by this lifecycle's account.
    public var isShowing: Bool { kind != nil }

    public mutating func handle(_ event: Event) -> Action {
        switch event {
        case let .shown(kind):
            self.kind = kind
            hovered = false
            return .startTimer
        case .hoverBegan:
            guard let kind, kind.holdsWhileHovered else { return .nothing }
            hovered = true
            return .cancelTimer
        case .hoverEnded:
            // A hover exit that arrives after the notice has gone — SwiftUI
            // can deliver one as the window is ordered out — must not start a
            // timer, which would later end whatever the user is doing then.
            guard kind != nil, hovered else { return .nothing }
            hovered = false
            return .startTimer
        case .activityElsewhere:
            guard kind != nil else { return .nothing }
            end()
            return .dismiss
        case .timerFired:
            guard kind != nil, !hovered else { return .nothing }
            end()
            return .dismiss
        }
    }

    /// The notice went some other way — a hotkey press, a new selection, the
    /// session ending. Nothing that arrives afterwards may act on it.
    public mutating func end() {
        kind = nil
        hovered = false
    }
}
