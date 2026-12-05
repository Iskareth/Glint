//  EventPoster.swift — synthetic keystrokes, always aimed at one process.
//
//  PLAN §4.7 and §11: the paste is posted to the **source pid** with
//  `CGEvent.postToPid`, never as a global event, so it can never land in
//  Glint's own window or in whatever became frontmost. The explicit ⌘C read
//  strategy (§4.6 step 3d) obeys the same rule for the same reason: it runs at
//  spark-click time, the moment the panel is about to take key.
//
//  There is deliberately no "post globally" method on this seam. A method that
//  does not exist cannot be called by mistake.

import CoreGraphics
import Foundation

/// The two keystrokes Glint ever synthesises.
public enum Keystroke: String, Sendable, Equatable {
    /// Paste — the insertion pipeline's default strategy.
    case commandV
    /// Copy — explicit-invocation read strategy 3d only. Never on the passive
    /// path (PLAN §4.6 step 3, §5).
    case commandC
}

public protocol EventPoster: Sendable {
    /// Posts one keystroke to one process. Returns false when the events could
    /// not even be created; a `true` says nothing about whether the app acted
    /// on it, which is what the verification step is for.
    func post(_ keystroke: Keystroke, toPID pid: pid_t) -> Bool
}

public struct SystemEventPoster: EventPoster {
    public init() {}

    public func post(_ keystroke: Keystroke, toPID pid: pid_t) -> Bool {
        let virtualKey: CGKeyCode = switch keystroke {
        case .commandV: 0x09 // kVK_ANSI_V
        case .commandC: 0x08 // kVK_ANSI_C
        }
        let source = CGEventSource(stateID: .combinedSessionState)
        guard let keyDown = CGEvent(keyboardEventSource: source, virtualKey: virtualKey, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: virtualKey, keyDown: false)
        else { return false }
        keyDown.flags = .maskCommand
        keyUp.flags = .maskCommand
        keyDown.postToPid(pid)
        keyUp.postToPid(pid)
        return true
    }
}
