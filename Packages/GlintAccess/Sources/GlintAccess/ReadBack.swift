import Foundation
import GlintCore

/// How a write is judged by reading the field back: first against the whole
/// value it should now hold, and only then by counting copies of the answer.
///
/// **Why a prediction and not only a count.** The count asks "does the answer
/// appear once more than it did?", which is right only while the answer is
/// nowhere near where it lands. The owner's capture of 2026-09-24 — eight
/// pastes into Gmail, Notes and Slack, all with the same recorded answer —
/// broke it both ways:
///
/// - **Correct writes reported as failures**, behind a Paste button that would
///   have pasted a second copy. Replacing a draft that already held the answer
///   (one copy before, one after). Inserting after part of an earlier copy,
///   which splits it (one whole copy before, one after). Replacing a sentence
///   with an identical one, which changes nothing at all — and a real engine
///   does that too, for "Fix grammar" on a correct sentence.
/// - **An Insert that ate the selection reported as success**, because
///   replacing the selection with the answer also adds a copy. The popover
///   would have closed over the user's lost text.
///
/// A prediction has neither failure: the value before, the range the write
/// acts on and the payload together say exactly what the field should read.
/// All comparisons are on `normalisedForReadBack()`, so an editor's spacing
/// (Gmail's non-breaking spaces and paragraphs) is forgiven and different words
/// are not.
///
/// **The count stays, second.** A prediction needs the selected range and the
/// value to be counted in the same units, and Electron's off-by-one range
/// (APP-COMPAT Q5, unconfirmed) or a web area that counts differently would
/// make every correct write mispredicted. Where the prediction misses, the
/// count may still verify — except for the one shape that is itself evidence
/// of harm, an Insert that replaced the selection.
struct ReadBack: Sendable {
    enum Verdict: String, Sendable {
        /// The field reads exactly what the write should have made of it.
        case predicted
        /// The answer appears once more than it did. Weaker: it cannot say where.
        case oneMoreCopy
        /// An Insert landed on the selection instead of beside it.
        case replacedSelection
        /// The field reads as it did before the write.
        case unchanged
        /// The field changed, into none of the above.
        case differs

        var isVerified: Bool { self == .predicted || self == .oneMoreCopy }

        /// Worth reading again: an app that applies writes late (Chromium) has
        /// not necessarily finished.
        var mayStillChange: Bool { self == .unchanged || self == .differs }
    }

    private let before: String
    private let rawBefore: String
    /// The prediction matches the field as it already was, and the write was
    /// not a no-op — a Replace that only re-spaces the text ("join these
    /// lines"), or an Insert of nothing but whitespace. Normalisation cannot
    /// tell those from a paste that never landed, so the raw value has to have
    /// moved as well.
    private let requiresRawChange: Bool
    private let predicted: String?
    private let asReplace: String?
    private let needle: String
    private let baseline: Int

    /// - Parameters:
    ///   - before: the field's value, read before anything was written.
    ///   - payload: exactly what is written — separator and all.
    ///   - target: the selection the write acts on, in the value's UTF-16
    ///     offsets. A Replace swaps it out; an Insert goes at its end.
    init(before: String?, payload: String, target: NSRange?, action: PrimaryAction) {
        let value = before ?? ""
        self.before = value.normalisedForReadBack()
        rawBefore = value
        needle = payload.normalisedForReadBack()
        baseline = self.before.occurrences(of: needle)

        let text = value as NSString
        // Compared without adding the two halves: an app that reports
        // `NSNotFound` with a length would overflow `NSMaxRange` and trap.
        guard before != nil, let target, target.location >= 0, target.length >= 0,
              target.location <= text.length, target.length <= text.length - target.location
        else {
            predicted = nil
            asReplace = nil
            requiresRawChange = false
            return
        }
        let replaced = text.replacingCharacters(in: target, with: payload).normalisedForReadBack()
        switch action {
        case .replace:
            // An answer identical to the selection predicts the field as it
            // already was, and the first read confirms it. That is the truth —
            // the field reads what the user asked for — not a pass by default.
            // **Identical, not identical-after-normalising**: "one\ntwo" asked
            // to become "one two" normalises to the field it came from, and an
            // untouched field is then not the truth (`requiresRawChange`).
            predicted = replaced
            asReplace = nil
            requiresRawChange = replaced == self.before && payload != text.substring(with: target)
        case .insertAtCaret, .copy:
            let caret = NSRange(location: NSMaxRange(target), length: 0)
            let inserted = text.replacingCharacters(in: caret, with: payload).normalisedForReadBack()
            predicted = inserted
            requiresRawChange = inserted == self.before
            // A field that would read the same with the selection replaced as
            // it does untouched — the answer equal to the selection — makes
            // "replaced" indistinguishable from "not yet applied", and a stale
            // first read must not be reported as harm.
            asReplace = target.length > 0 && replaced != self.before ? replaced : nil
        }
    }

    func judge(_ after: String?) -> Verdict {
        let now = (after ?? "").normalisedForReadBack()
        if let predicted, now == predicted {
            return requiresRawChange && (after ?? "") == rawBefore ? .unchanged : .predicted
        }
        if let asReplace, now == asReplace { return .replacedSelection }
        if now.occurrences(of: needle) > baseline { return .oneMoreCopy }
        return now == before ? .unchanged : .differs
    }
}
