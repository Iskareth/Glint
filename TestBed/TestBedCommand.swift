//  TestBedCommand.swift — the control channel, shared in spirit with the tests.
//
//  The bed is driven from another process, because that is the only thing worth
//  testing: reading your own accessibility tree short-circuits the messaging
//  layer, the per-element timeouts and the serialisation that every real read
//  goes through — and `GuardRail` refuses a target whose pid is Glint's own, so
//  a self-read is refused by design before it starts.
//
//  `DistributedNotificationCenter` rather than a socket or a file: it is two
//  lines on each side, it needs no entitlement with the sandbox off, and the
//  bed can answer, which is what lets a test *wait* for a surface to be ready
//  rather than sleep and hope.

import Foundation

public enum TestBedChannel {
    /// Sent by a test. `userInfo` carries `TestBedCommand`'s keys.
    public static let command = Notification.Name("com.iskareth.glint.testbed.command")
    /// Sent by the bed once the surface is focused and the selection is made.
    public static let ready = Notification.Name("com.iskareth.glint.testbed.ready")

    public enum Key {
        public static let surface = "surface"
        public static let text = "text"
        public static let location = "location"
        public static let length = "length"
        /// Echoed back on `ready`: what the bed believes is selected, so a test
        /// can tell "the reader is wrong" from "the bed never selected".
        public static let selected = "selected"
        public static let pid = "pid"
        /// Optional, text surfaces only: after selecting, put this in as
        /// **uncommitted input-method text** — the call a Japanese or Pinyin
        /// input method makes (`NSTextInputClient.setMarkedText`), replacing
        /// the selection the way typing into one does. Lets IME composition be
        /// tested without anyone installing an input source (PLAN §7, M2).
        public static let marked = "marked"
        /// Echoed back on `ready`: the marked range the text view reports,
        /// "location,length", or "" when nothing is marked.
        public static let markedRange = "markedRange"
        /// Echoed back on `ready` for the capture bed: its magenta area in
        /// AppKit global points, "x,y,width,height" — where the gated pixel
        /// test draws its capture (M5, `CaptureLiveTests`).
        public static let frame = "frame"
    }

    public enum Surface: String, CaseIterable {
        case textView
        case textField
        case secureField
        case webArea
        /// Not a text surface: a window of solid magenta, 300 × 200 points,
        /// with a secure field in it, for the screenshot pixel test (M5).
        /// A capture that leaves the bed out holds no magenta; one that
        /// does not is mostly magenta.
        case captureBed
    }
}
