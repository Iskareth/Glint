//  Copy+Resilience.swift — the words for an engine Glint has stopped on a CLI
//  it does not know (lane W of the owner's rule of 2026-11-26; the
//  resilience design's §5.7, AL-5). Pinned by `CopyResilienceTests`.

import GlintCore

extension Copy {
    public enum Resilience {
        // MARK: - The breaker (§5.5, §5.7)

        /// The act that tripped it: what may have happened, where, and that
        /// acting with that engine is off until Glint's next update.
        /// `connections` are the user's own names, said on screen only.
        public static func breakerTripped(_ engine: EngineID, connections: String) -> String {
            "\(Copy.label(engine)) may have made a change in \(connections) without asking you, so Glint has turned "
                + "off \(Copy.label(engine)) actions until its next update."
        }

        /// Every later act while the breaker holds: nothing spawned.
        public static func breakerHolds(_ engine: EngineID) -> String {
            "\(Copy.label(engine)) may have made a change without asking you, so Glint has turned off "
                + "\(Copy.label(engine)) actions until its next update. Nothing was sent."
        }

        // MARK: - Tell Glint's maker (AL-5, O11 a)

        /// The link on a breaker's row and on an act stopped because the CLI
        /// changed: it opens a prefilled issue in the browser.
        public static let tellMaker = "Tell Glint's maker"

        /// VoiceOver's hint for it: where it goes, and that nothing is sent.
        public static let tellMakerHint =
            "Opens a prefilled report on GitHub in your browser. Nothing is sent unless you submit it."
    }
}
